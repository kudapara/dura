require "test_helper"
require "csv"

# Multi-currency slice 4: every read shows each currency on its own, then a
# labelled "≈" line; a single-currency household reads exactly as before.
class MultiCurrencyReadsTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(name: "Kitchen")
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    @token = Session.issue_token!(user: @user, name: "Test agent").token
  end

  def api(method, path, params: nil, headers: {})
    send(method, "/api/v1#{path}", params: params, headers: headers.merge("Authorization" => "Bearer #{@token}"), as: params && :json)
    response.parsed_body
  end

  def hh(path = "") = "/households/#{@household.id}#{path}"

  # AE8's household: $100, ZiG 3,000 (bought at 30 per $1 on 11 Dec), R200.
  def three_currencies!
    @zig = @household.envelopes.create!(name: "ZiG transport", currency_code: "ZWG")
    @rand = @household.envelopes.create!(name: "Rand", currency_code: "ZAR")
    cash_in!(@household, { @groceries => 10_100 })
    travel_to Time.zone.local(2026, 12, 11, 9) do
      Ledger::Exchange.call(household: @household, user: @user, from_id: @groceries.id, to_id: @zig.id, from_cents: 100, to_cents: 3_000)
    end
    cash_in!(@household, { @rand => 20_000 })
    Ledger::Exchange.call(household: @household, user: @user, from_id: @rand.id, to_id: @groceries.id, from_cents: 1_800, to_cents: 100)
    Ledger::Exchange.call(household: @household, user: @user, from_id: @groceries.id, to_id: @rand.id, from_cents: 100, to_cents: 1_800)
  end

  test "single currency: no per-currency rows beyond the one, no ≈ figure, the same CSV header" do
    cash_in!(@household, { @groceries => 5_000 })
    body = api(:get, hh)
    assert_equal 5_000, body.dig("data", "totals", "cash_in_envelopes_cents")
    assert_equal [ "USD" ], body.dig("data", "totals_by_currency").map { it["currency_code"] }
    assert_nil body.dig("data", "approximate_home_total")
    assert_equal "USD", body.dig("data", "envelopes", 0, "currency_code")

    sign_in_as @user
    get export_path(format: :csv)
    assert_equal %w[entry_id occurred_at kind recorded_by note voided_at reversal_of account amount], CSV.parse(response.body).first
    get root_path
    assert_select ".onhand", text: /\$50\.00/
    assert_select ".approx", 0
  end

  test "AE8: the table shows three currency lines and one ≈ line, never a bare sum" do
    three_currencies!
    sign_in_as @user
    get root_path
    # The home currency leads; every other currency has its own line (rebrand hero).
    assert_select ".onhand .onhand-fig", text: "$100.00"
    assert_select ".hero-cur", text: "R200.00 · ZiG30.00"
    assert_select ".approx", text: "≈ $112.11 (R at 18 per $1, set #{I18n.l(@household.today, format: :short)}; ZiG at 30 per $1, set 11 Dec)"
  end

  test "AE7: a new rate changes only the ≈ line, and names it" do
    three_currencies!
    before = @zig.reload.balance_cents
    Ledger::Exchange.call(household: @household, user: @user, from_id: @groceries.id, to_id: @zig.id, from_cents: 100, to_cents: 3_200)
    assert_equal before + 3_200, @zig.reload.balance_cents
    approx = Ledger::Snapshot.new(@household).approx_home(Ledger::Snapshot.new(@household).cash_by_currency)
    assert_match "ZiG at 32 per $1", approx.text
  end

  test "a currency never exchanged gets no ≈ figure, and says why" do
    rand = @household.envelopes.create!(name: "Rand", currency_code: "ZAR")
    cash_in!(@household, { rand => 20_000 })
    approx = Ledger::Snapshot.new(@household).approx_home({ "USD" => 0, "ZAR" => 20_000 })
    assert_nil approx.cents
    assert_equal [ "ZAR" ], approx.missing
    assert_match "change some Rand once", approx.text
  end

  test "API: totals per currency, the ≈ figure with its rates, currency on every money object" do
    three_currencies!
    data = api(:get, hh)["data"]
    assert_equal 10_000, data.dig("totals", "cash_in_envelopes_cents"), "the plain total is the home currency's only"
    rows = data["totals_by_currency"].index_by { it["currency_code"] }
    assert_equal [ "USD", "ZAR", "ZWG" ], data["totals_by_currency"].map { it["currency_code"] }
    assert_equal [ 3_000, "ZiG30.00" ], rows["ZWG"].values_at("cash_in_envelopes_cents", "cash_in_envelopes")
    assert_equal [ 20_000, "R200.00" ], rows["ZAR"].values_at("cash_in_envelopes_cents", "cash_in_envelopes")
    approx = data["approximate_home_total"]
    assert_equal 11_211, approx["amount_cents"]
    assert_equal({ "ZWG" => "30", "ZAR" => "18" }, approx["rates"].to_h { [ it["currency_code"], it["per_home_unit"] ] })
    zig = data["envelopes"].find { it["name"] == "ZiG transport" }
    assert_equal [ "ZWG", 3_000, "ZiG30.00" ], zig.values_at("currency_code", "balance_cents", "balance")
  end

  test "API: record an exchange with two amounts, or a rate the person gave, never neither" do
    zig = @household.envelopes.create!(name: "ZiG transport", currency_code: "ZWG")
    cash_in!(@household, { @groceries => 10_000 })

    body = api(:post, hh("/exchanges"), params: { from_envelope_id: @groceries.id, to_envelope_id: zig.id, from_amount: "1", to_amount: "30" })
    assert_response :created
    entry = body.dig("data", "entry")
    assert_equal "exchange", entry["kind"]
    assert_equal "Changed $1.00 to ZiG30.00 (Groceries to ZiG transport, ZiG30 per $1)", entry["summary"]
    assert_equal [ "USD", "ZWG", "30", "0.0333" ], entry["exchange"].values_at("from_currency_code", "to_currency_code", "rate", "inverse_rate")
    assert_equal %w[USD USD ZWG ZWG], entry["postings"].map { it["currency_code"] }
    assert_equal({ "Groceries" => "$99.00", "ZiG transport" => "ZiG30.00" }, body.dig("data", "envelopes").to_h { [ it["name"], it["balance"] ] })

    api(:post, hh("/exchanges"), params: { from_envelope_id: @groceries.id, to_envelope_id: zig.id, from_amount: "2", rate: "32.5" })
    assert_response :created
    assert_equal 3_000 + 6_500, zig.reload.balance_cents

    api(:post, hh("/exchanges"), params: { from_envelope_id: @groceries.id, to_envelope_id: zig.id, from_amount: "2" })
    assert_response :bad_request
    api(:post, hh("/exchanges"), params: { from_envelope_id: @groceries.id, to_envelope_id: zig.id, from_amount: "2", rate: "lots" })
    assert_response :bad_request
    api(:post, hh("/exchanges"), params: { from_envelope_id: @groceries.id, to_envelope_id: env(@household, "Transport").id, from_amount: "1", to_amount: "1" })
    assert_response :unprocessable_entity
  end

  test "API: an envelope can be created in another currency; tenancy holds for exchanges" do
    body = api(:post, hh("/envelopes"), params: { name: "Rand", currency_code: "ZAR" })
    assert_response :created
    assert_equal "ZAR", body.dig("data", "currency_code")

    other = create_household(name: "Theirs")
    theirs = other.envelopes.create!(name: "Their ZiG", currency_code: "ZWG")
    api(:post, hh("/exchanges"), params: { from_envelope_id: @groceries.id, to_envelope_id: theirs.id, from_amount: "1", to_amount: "30" })
    assert_response :not_found
    api(:post, "/households/#{other.id}/exchanges", params: { from_envelope_id: theirs.id, to_envelope_id: @groceries.id, from_amount: "1", to_amount: "1" })
    assert_response :not_found
    assert_equal 0, Exchange.count
  end

  test "AE9: the CSV has a currency on every row once a second currency is used, and both legs of an exchange" do
    three_currencies!
    sign_in_as @user
    get export_path(format: :csv)
    rows = CSV.parse(response.body, headers: true)
    assert_equal "currency", rows.headers.last
    exchange_rows = rows.select { it["kind"] == "exchange" }
    assert_includes exchange_rows.map { [ it["account"], it["amount"], it["currency"] ] }, [ "envelope:ZiG transport", "30.00", "ZWG" ]
    assert_includes exchange_rows.map { [ it["account"], it["currency"] ] }, [ "external:exchange", "USD" ]
    assert rows.select { it["entry_id"] }.all? { it["currency"].present? }

    get export_path(format: :json)
    json = response.parsed_body
    assert_equal "ZWG", json["envelopes"].find { it["name"] == "ZiG transport" }["currency_code"]
    exchange = json["entries"].find { it["kind"] == "exchange" }
    assert_equal %w[USD ZWG], exchange["exchange"].values_at("from_currency_code", "to_currency_code")
    assert exchange["postings"].all? { it["currency_code"] }
  end

  test "the month summary lists each currency, then ≈" do
    three_currencies!
    spend!(@household, @zig, 1_000)
    sign_in_as @user
    get month_summary_path
    assert_response :success
    assert_select ".cur-card tr", text: /ZiG.*ZiG10\.00/m
    assert_select ".approx", text: /Spent ≈/
  end
end
