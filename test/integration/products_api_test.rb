require "test_helper"
require "stringio"
load Rails.root.join("cli/dura").to_s unless defined?(Dura::CLI)

# "What we buy" through the API and the dura CLI: the same figures as the
# web pages, and the writes that tidy the catalogue. Nothing moves money.
class ProductsApiTest < ActionDispatch::IntegrationTest
  class SessionClient
    def initialize(test, token) = (@test, @token = test, token)

    def get(path, query = {}) = request(:get, path, query.compact.presence)
    def post(path, body = {}, files: nil) = request(:post, path, body, json: true)
    def patch(path, body = {}) = request(:patch, path, body, json: true)
    def put(path, body = {}) = request(:put, path, body, json: true)
    def delete(path) = request(:delete, path, nil)

    def request(method, path, params, json: false)
      headers = { "Authorization" => "Bearer #{@token}", "Idempotency-Key" => (SecureRandom.uuid if method != :get) }.compact
      @test.send(method, "/api/v1#{path}", params: params, headers: headers, as: (:json if json))
      body = @test.response.parsed_body
      raise Dura::ApiError.new(@test.response.status, body) unless @test.response.status.between?(200, 299)
      body
    end
  end

  setup do
    travel_to Time.zone.local(2026, 12, 18, 12)
    @household = create_household(user: create_user("Kuda"), name: "Paradzayi family")
    @kuda = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 200_000 })
    @token = Session.issue_token!(user: @kuda, name: "cli").token
    @dir = Dir.mktmpdir
    @today = @household.today
    @products = Catalogue::Products.new(@household)
    [ 21, 14, 7 ].each { bought("Bread", 120, days_ago: it) }
    [ 50, 40, 30 ].each { bought("Sugar", 300, days_ago: it, size: "2kg") }
    bought("Sugar", 240, days_ago: 20, merchant: "Mohammed Mussa", size: "2kg")
    bought("Chocolate", 300, days_ago: 3)
  end

  teardown do
    travel_back
    FileUtils.remove_entry(@dir)
  end

  def bought(name, cents, days_ago:, merchant: "OK Mart", size: nil)
    on = @today - days_ago
    entry = spend!(@household, @groceries, cents, occurred_at: @household.zone.local(on.year, on.month, on.day, 12))
    PurchaseLine.create!(household: @household, product: @products.for(name), entry: entry, source: "receipt", name: name,
      merchant: merchant, purchased_on: on, amount_cents: cents, size: size, currency_code: @household.currency_code)
  end

  def api(method, path, params = nil)
    send(method, "/api/v1/households/#{@household.id}#{path}", params: params,
      headers: { "Authorization" => "Bearer #{@token}", "Idempotency-Key" => (SecureRandom.uuid if method != :get) }.compact, as: (:json if method != :get))
    response.parsed_body
  end

  def dura(*argv)
    out, err = StringIO.new, StringIO.new
    config = Dura::Config.new(File.join(@dir, "kuda.json"))
    config.save(token: "x", household_id: @household.id)
    cli = Dura::CLI.new([ "--human", *argv ], out: out, err: err, config: config)
    cli.instance_variable_set(:@client, SessionClient.new(self, @token))
    [ cli.run, out.string, err.string ]
  end

  def product(name) = @household.products.find_by!(name: name)

  test "the list, one item, what is due and where to cut" do
    body = api(:get, "/products")
    assert_response :success
    assert_equal %w[Sugar Bread Chocolate], body["data"].map { it["name"] }
    sugar = body["data"].first
    assert_equal [ 4, 1_140, "$11.40", 10, "staple" ], sugar.values_at("times", "spent_cents", "spent", "gap_days", "rhythm")
    assert_equal 1.0, body.dig("meta", "itemised", "share")

    detail = api(:get, "/products/#{product("Sugar").id}")["data"]
    assert_equal [ "Mohammed Mussa", "OK Mart" ], detail["shops"].map { it["merchant"] }
    assert_equal 4, detail["purchases"].size

    due = api(:get, "/products/due")["data"]
    assert_equal %w[Sugar Bread], due["items"].map { it["name"] }
    assert_equal 420, due["total_cents"]
    assert_equal [ [ "Bread", "weekly", 120 ] ], due["bill_suggestions"].map { it.values_at("name", "repeat", "amount_cents") }

    cuts = api(:get, "/products/cuts")["data"]
    assert_equal [ "Chocolate" ], cuts["nice_to_haves"].map { it["name"] }
    assert_equal [ [ "Sugar", "Mohammed Mussa" ] ], cuts["cheaper_shops"].map { it.values_at("name", "cheapest_shop") }

    api(:get, "/products?period=decade")
    assert_response :bad_request
  end

  test "tagging, merging and listing a spend's items, and another household is a 404" do
    body = api(:patch, "/products/#{product("Chocolate").id}", { necessity: "need" })
    assert_equal [ "need", false ], body["data"].values_at("necessity", "necessity_suggested")

    bought("White sugar", 310, days_ago: 2)
    body = api(:post, "/products/#{product("White sugar").id}/merge", { into_id: product("Sugar").id })
    assert_equal [ "Sugar", 5 ], body["data"].values_at("name", "times")

    entry = spend!(@household, @groceries, 1_000)
    body = api(:put, "/entries/#{entry.id}/items", { items: [ { name: "Tomatoes", amount: "2.50" }, { name: "Onions" } ] })
    assert_response :success
    assert_equal [ [ "Tomatoes", 250, false ], [ "Onions", 750, true ] ], body["data"].map { it.values_at("product_name", "amount_cents", "estimated") }
    assert_equal 2, api(:get, "/entries/#{entry.id}/items")["data"].size
    api(:put, "/entries/#{entry.id}/items", { text: "beef 20" })
    assert_response :unprocessable_entity

    other = create_household(name: "Other")
    theirs = other.products.create!(name: "Bread", key: "bread", aisle: "pantry")
    api(:get, "/products/#{theirs.id}")
    assert_response :not_found
    api(:post, "/products/#{product("Bread").id}/merge", { into_id: theirs.id })
    assert_response :not_found
  end

  test "dura buying reads and tidies the same records" do
    code, out, err = dura("buying")
    assert_equal 0, code, err
    assert_match(/Sugar  4×  usually \$3\.00  spent \$11\.40  \(every 10 days\)/, out)
    assert_match "Chocolate  1×  usually $3.00  spent $3.00  (one-off, nice-to-have)", out
    assert_match "100% of the $18.00 spent in this time is itemised.", out

    code, out, = dura("buying", "due")
    assert_equal 0, code
    assert_match "That shop would cost about $4.20.", out
    assert_match "Could be a bill: Bread, $1.20 weekly", out

    code, out, = dura("buying", "cuts")
    assert_equal 0, code
    assert_match "Sugar  Mohammed Mussa instead of OK Mart", out
    assert_match "Chocolate  $1.76 a month (a guess)", out

    code, out, err = dura("buying", "need", "choc")
    assert_equal 0, code, err
    assert_match "✓ Chocolate is a need.", out
    assert_equal "need", product("Chocolate").necessity

    code, out, = dura("buying", "item", "sugar")
    assert_equal 0, code
    assert_match "Mohammed Mussa: $2.40 (1×)", out

    entry = spend!(@household, @groceries, 1_000)
    code, out, err = dura("buying", "items", entry.id.to_s, "tomatoes 2.50", "onions")
    assert_equal 0, code, err
    assert_match "✓ Listed 2 items on that spend. Nothing moved.", out
    assert_match "Onions  about $7.50", out

    bought("White sugar", 310, days_ago: 2)
    code, out, err = dura("buying", "merge", "white sugar", "--into", "Sugar")
    assert_equal 0, code, err
    assert_match "✓ White sugar is now part of Sugar (5 purchases).", out
  end

  test "the coach's read of what the household buys is built but not offered to the model yet" do
    spend!(@household, @groceries, 1_800, occurred_at: 2.days.ago)
    assert_nil Coach::Tools.for(@household).find { it.name == "what_we_buy" }, "waits for the Privacy Notice to describe it"
    result = Coach::Tools::WhatWeBuy.new(@household).execute
    assert_equal 50, result.dig(:last_90_days, :itemised_share_percent)
    assert_equal "Sugar", result[:top_items].first[:name]
    assert_equal [ "Chocolate" ], result[:nice_to_haves].map { it[:name] }
    assert_equal [ "Sugar" ], result[:cheaper_shops].map { it[:name] }

    empty = Coach::Tools::WhatWeBuy.new(create_household(name: "New")).execute
    assert_equal [], empty[:items]
  end
end
