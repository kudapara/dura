require "test_helper"
require "stringio"
load Rails.root.join("cli/dura").to_s unless defined?(Dura::CLI)

# The `dura debts` commands end to end: the real CLI talking to the real API
# through this integration session.
class DebtsCliTest < ActionDispatch::IntegrationTest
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
    travel_to Time.zone.local(2026, 12, 14, 12)
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 50_000 })
    @token = Session.issue_token!(user: @rudo, name: "cli").token
    @dir = Dir.mktmpdir
  end

  teardown do
    travel_back
    FileUtils.remove_entry(@dir)
  end

  def dura(*argv, json: false)
    out, err = StringIO.new, StringIO.new
    config = Dura::Config.new(File.join(@dir, "rudo.json"))
    config.save(token: "x", household_id: @household.id)
    cli = Dura::CLI.new([ (json ? "--json" : "--human"), *argv ], out: out, err: err, config: config)
    cli.instance_variable_set(:@client, SessionClient.new(self, @token))
    [ cli.run, out.string, err.string ]
  end

  test "add debts, read and save the plan, pay, correct, archive and reopen by CLI" do
    code, out, = dura("debts")
    assert_equal 0, code
    assert_match "No debts in the plan", out

    code, out, err = dura("debts", "add", "Visa", "1000", "--rate", "12", "--minimum", "100", "--kind", "credit-card", "--lender", "First Bank")
    assert_equal 0, code, err
    assert_match "✓ Added Visa: $1,000.00 owed, 12% a year, $100.00 a month", out
    assert_match "Nothing moved.", out
    assert_equal 0, dura("debts", "add", "Edgars", "200", "--minimum", "20", "--kind", "store_account").first

    code, out, = dura("debts")
    assert_match "Highest interest first, $0.00 extra a month ($120.00 to debt in all)", out
    assert_match(/1\s+Visa\s+\$1,000\.00\s+\$100\.00\/mo  paid off/, out)
    assert_match "Estimates from the figures entered. Nothing here moves money.", out

    code, out, = dura("debts", "plan", "--strategy", "smallest-balance", "--extra", "50")
    assert_match "Smallest balance first, $50.00 extra a month", out
    assert_match "less interest than minimums only", out
    assert_nil @household.reload.debt_plan, "a what-if saves nothing"
    code, out, = dura("debts", "plan", "--strategy", "smallest-balance", "--extra", "50", "--save")
    assert_match "— saved", out
    assert_equal [ "smallest_balance", 5_000 ], [ @household.reload.debt_plan.strategy, @household.debt_plan.extra_cents ]

    code, out, err = dura("debts", "pay", "visa", "100", "--note", "Dec")
    assert_equal 0, code, err
    assert_match "✓ Logged on Visa: $900.00 left. Nothing moved in your envelopes.", out

    code, out, err = dura("debts", "pay", "visa", "100", "--from", "groceries")
    assert_equal 0, code, err
    assert_match "Spent $100.00 from Groceries", out
    assert_match "✓ Logged on Visa: $800.00 left.", out
    assert_equal 40_000, @groceries.reload.balance_cents

    code, out, = dura("debts", "correct", "visa", "820", "--note", "Statement")
    assert_match "balance corrected to $820.00", out
    code, out, = dura("debts", "edit", "visa", "--rate", "18")
    assert_match "18% a year", out

    code, out, = dura("debt", "visa")
    assert_match "Visa (Credit card, owed to First Bank) — active", out
    assert_match "Rudo corrected the balance to $820.00 — Statement", out

    assert_equal 0, dura("debts", "archive", "edgars").first
    assert_equal 0, dura("debts", "reopen", "edgars").first
    code, out, = dura("debts", "paid-off", "edgars")
    assert_match "✓ Edgars is paid off. Well done.", out

    code, _out, err = dura("debts", "edit", "visa")
    assert_equal 2, code
    assert_match "Nothing to change", err

    code, out, = dura("debts", json: true)
    assert_equal [ "Visa" ], JSON.parse(out)["data"]["debts"].map { it["name"] }
  end
end
