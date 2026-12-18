require "test_helper"
require "stringio"
load Rails.root.join("cli/dura").to_s unless defined?(Dura::CLI)

# The `dura investments` and `dura costs` commands end to end: the real CLI talking to the real API
# through this integration session.
class InvestmentsCliTest < ActionDispatch::IntegrationTest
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
  end

  teardown do
    travel_back
    FileUtils.remove_entry(@dir)
  end

  def dura(*argv, json: false)
    out, err = StringIO.new, StringIO.new
    config = Dura::Config.new(File.join(@dir, "kuda.json"))
    config.save(token: "x", household_id: @household.id)
    cli = Dura::CLI.new([ (json ? "--json" : "--human"), *argv ], out: out, err: err, config: config)
    cli.instance_variable_set(:@client, SessionClient.new(self, @token))
    [ cli.run, out.string, err.string ]
  end

  test "add a stand, pay it with two costs, read it, edit, archive and reopen by CLI" do
    code, out, = dura("investments")
    assert_equal 0, code
    assert_match "No investments yet", out

    code, out, err = dura("investments", "add", "Stand 7001", "--price", "16618", "--monthly", "265", "--by", "2032-12-31",
      "--payee", "Rawson Properties", "--from", "groceries")
    assert_equal 0, code, err
    assert_match "✓ Added Stand 7001", out
    assert_match "$16,618.00 to pay. Nothing moved", out

    code, out, err = dura("investments", "pay", "stand", "500", "--cost", "Platform fee=16.80", "--cost", "bank charge=8.75", "--note", "First")
    assert_equal 0, code, err
    assert_match "✓ Paid $525.55 into Stand 7001 from Groceries ($500.00 toward it, $25.55 costs)", out
    assert_match "Groceries: $1,474.45 in cash", out
    assert_match "✓ Stand 7001: $500.00 paid, $16,118.00 left · costs so far $25.55.", out
    assert_equal 147_445, @groceries.reload.balance_cents

    code, out, err = dura("investments", "pay", "stand", "--cost", "IMTT=10", "--date", "2026-12-10")
    assert_equal 0, code, err
    assert_match "costs so far $35.55", out
    assert_equal "fee", @household.charge_types.find_by!(name: "IMTT").category

    code, out, = dura("investments")
    assert_match "Stand 7001 (Rawson Properties)", out
    assert_match "$500.00 paid of $16,618.00 (3%), $16,118.00 left", out
    assert_match "Extra costs $35.55 · paid out so far $535.55 · will have cost $16,653.55 in all", out

    code, out, = dura("investment", "stand")
    assert_match "$265.00 a month: paid off January 2032 (this month $500.00)", out
    assert_match(/Platform fee\s+\$16\.80  \(fee\)/, out)
    assert_match "2026-12-18  $525.55 from Groceries: $500.00 toward it, ", out
    assert_match "— First (entry #", out

    code, out, = dura("investments", "edit", "stand", "--price", "17000")
    assert_match "$500.00 paid of $17,000.00", out
    code, _out, err = dura("investments", "edit", "stand")
    assert_equal 2, code
    assert_match "Nothing to change", err

    shares = dura("investments", "add", "Unit trust")
    assert_equal 0, shares.first
    code, _out, err = dura("investments", "pay", "unit", "50")
    assert_equal 2, code
    assert_match "Add --from ENVELOPE", err
    code, _out, err = dura("investments", "pay", "unit", "--from", "groceries")
    assert_equal 2, code
    assert_match "Give an AMOUNT", err

    assert_match "✓ Archived Unit trust", dura("investments", "archive", "unit")[1]
    assert_no_match(/Unit trust/, dura("investments")[1])
    assert_match "Unit trust — archived", dura("investments", "--all")[1]
    assert_match "✓ Unit trust is open again.", dura("investments", "reopen", "unit")[1]

    code, out, = dura("investments", json: true)
    assert_equal [ "Stand 7001", "Unit trust" ], JSON.parse(out)["data"].map { it["name"] }
  end

  test "list, add, rename and archive costs by CLI" do
    code, out, = dura("costs")
    assert_equal 0, code
    assert_match(/Bank charge\s+fee/, out)
    assert_match(/Capital gains tax\s+tax/, out)
    assert_match "✓ Added Transfer duty (tax).", dura("costs", "add", "Transfer duty", "--kind", "tax")[1]
    assert_match "✓ Now Stamp duty.", dura("costs", "rename", "transfer", "Stamp duty")[1]
    assert_match "✓ Archived Stamp duty.", dura("costs", "archive", "stamp")[1]
    assert_no_match(/Stamp duty/, dura("costs")[1])
    assert_match(/Stamp duty\s+tax  \(archived\)/, dura("costs", "--all")[1])
  end
end
