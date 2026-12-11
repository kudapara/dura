require "test_helper"
require "stringio"
load Rails.root.join("cli/dura").to_s unless defined?(Dura::CLI)

# The CLI's own rules (no server needed): name matching that won't guess with
# money on the line, exit codes, and JSON vs human output. The API it talks
# to is covered end to end in test/integration/api_test.rb.
class DuraCliTest < ActiveSupport::TestCase
  ENVELOPES = [
    { "id" => 1, "name" => "Groceries", "kind" => "envelope" },
    { "id" => 2, "name" => "Transport", "kind" => "envelope" },
    { "id" => 3, "name" => "Airtime & data", "kind" => "envelope" },
    { "id" => 4, "name" => "Gas", "kind" => "envelope" },
    { "id" => 5, "name" => "Piggy bank", "kind" => "piggy" }
  ].freeze

  class FakeClient
    attr_reader :requests

    def initialize(responses) = (@responses = responses; @requests = [])

    def get(path, query = {}) = respond("GET", path, query)
    def post(path, body = {}, files: nil) = respond("POST", path, body.merge(files ? { files: files } : {}))
    def patch(path, body = {}) = respond("PATCH", path, body)
    def put(path, body = {}) = respond("PUT", path, body)
    def delete(path) = respond("DELETE", path, nil)

    def respond(method, path, payload)
      @requests << [ method, path, payload ]
      @responses.fetch("#{method} #{path}") { raise "unexpected #{method} #{path}" }
    end
  end

  setup do
    @dir = Dir.mktmpdir
    @config = Dura::Config.new(File.join(@dir, "config.json"))
  end

  teardown { FileUtils.remove_entry(@dir) }

  def run_cli(*argv, client: nil, config: @config)
    out, err = StringIO.new, StringIO.new
    cli = Dura::CLI.new(argv, out: out, err: err, config: config)
    cli.instance_variable_set(:@client, client) if client
    code = cli.run
    [ code, out.string, err.string ]
  end

  def cli_with_envelopes
    Dura::CLI.new([], out: StringIO.new, err: StringIO.new, config: @config).tap do |cli|
      cli.instance_variable_set(:@envelopes, { false => ENVELOPES })
      cli.instance_variable_set(:@household_id, 9)
    end
  end

  test "recap asks for a month or a year and prints the figures" do
    data = {
      "period" => { "label" => "2026-12" },
      "cash_in" => "$250", "spent" => "$60", "saved" => "$40", "exchange_cost" => "$25",
      "entries" => 3, "best_streak" => 4,
      "top_envelopes" => [ { "name" => "Groceries", "emoji" => "🛒", "spent" => "$60", "share_pct" => 100 } ],
      "stamps" => [ { "name" => "First stuffing" } ],
      "piggy" => { "balance" => "$40", "goal" => "$400", "progress_pct" => 10 }
    }
    client = FakeClient.new("GET /households/9/recap" => { "data" => data })
    @config.save(token: "x", household_id: 9)

    code, out, err = run_cli("--human", "--household", "9", "recap", "2026-12", client: client)
    assert_equal 0, code, err
    assert_match "2026-12: came in $250", out
    assert_match "Groceries: $60 (100%)", out
    assert_match "Stamps: First stuffing", out
    assert_equal [ [ "GET", "/households/9/recap", { month: "2026-12" } ] ], client.requests

    run_cli("--household", "9", "recap", "--year", "2026", client: client)
    assert_equal [ "GET", "/households/9/recap", { year: "2026" } ], client.requests.last
  end

  test "envelope names: exact, unique prefix, unique substring, id, piggy" do
    cli = cli_with_envelopes
    assert_equal 1, cli.send(:envelope_id, "groceries")
    assert_equal 1, cli.send(:envelope_id, "GROC")
    assert_equal 3, cli.send(:envelope_id, "airtime")
    assert_equal 3, cli.send(:envelope_id, "time & d")
    assert_equal 4, cli.send(:envelope_id, "4")
    assert_equal 5, cli.send(:envelope_id, "piggy")
  end

  test "envelope names: short or ambiguous references are refused, not guessed" do
    cli = cli_with_envelopes
    assert_raises(Dura::UsageError) { cli.send(:envelope_id, "a") }
    assert_raises(Dura::UsageError) { cli.send(:envelope_id, "gr") }
    error = assert_raises(Dura::UsageError) { cli.send(:envelope_id, "rocket") }
    assert_match(/Try: Groceries, Transport/, error.message)
    assert_raises(Dura::UsageError) { cli.send(:envelope_id, "99") }
  end

  test "not logged in is a usage error (exit 2)" do
    with_env("DURA_TOKEN" => nil) do
      code, _out, err = run_cli("table")
      assert_equal 2, code
      assert_match(/Not logged in/, err)
    end
  end

  test "unknown command and missing arguments exit 2" do
    assert_equal 2, run_cli("frobnicate").first
    @config.save(token: "dura_x", household_id: 9)
    code, _out, err = run_cli("spend", client: FakeClient.new({}))
    assert_equal 2, code
    assert_match(/Missing envelope\. Run `dura help spend`/, err)
  end

  test "spend sends units, resolves names and prints JSON when asked" do
    @config.save(token: "dura_x", household_id: 9)
    client = FakeClient.new(
      "GET /households/9/envelopes" => { "data" => ENVELOPES },
      "POST /households/9/spends" => { "data" => { "entry" => { "id" => 7, "summary" => "Spent $74.99 from Groceries" }, "envelopes" => [] } }
    )
    code, out, _err = run_cli("--json", "spend", "groceries", "74.99", "Peanut", "butter", "--from", "transport", client: client)
    assert_equal 0, code
    assert_equal 7, JSON.parse(out).dig("data", "entry", "id")
    _, path, body = client.requests.last
    assert_equal "/households/9/spends", path
    assert_equal({ envelope_id: 1, amount: "74.99", note: "Peanut butter", paid_from_envelope_id: 2 }, body)
  end

  test "cash-in splits and human output" do
    @config.save(token: "dura_x", household_id: 9)
    client = FakeClient.new(
      "GET /households/9/envelopes" => { "data" => ENVELOPES },
      "POST /households/9/cash_ins" => { "data" => { "entry" => { "id" => 8, "summary" => "Cashed in $100 from Payoneer" },
        "envelopes" => [ { "name" => "Groceries", "emoji" => "🛒", "kind" => "envelope", "balance" => "$60" } ] } }
    )
    code, out, _err = run_cli("--human", "cash-in", "100", "--split", "groceries=60", "--split", "piggy=40", client: client)
    assert_equal 0, code
    assert_includes out, "✓ Cashed in $100 from Payoneer  (entry #8)"
    assert_includes out, "🛒 Groceries: $60 in cash"
    assert_equal [ { envelope_id: 1, amount: "60" }, { envelope_id: 5, amount: "40" } ], client.requests.last.last[:splits]
  end

  test "allowance resolves the member and envelope and posts to allowances" do
    @config.save(token: "dura_x", household_id: 9)
    client = FakeClient.new(
      "GET /households/9/envelopes" => { "data" => ENVELOPES },
      "GET /households/9/members" => { "data" => [ { "id" => 3, "first_name" => "Kuda" }, { "id" => 4, "first_name" => "Rudo" } ] },
      "POST /households/9/allowances" => { "data" => { "entry" => { "id" => 11, "summary" => "Spent $25 from Transport: Allowance → Kuda" },
        "envelopes" => [] } }
    )
    code, out, _err = run_cli("--human", "allowance", "kuda", "25", "October", "--from", "transport", client: client)
    assert_equal 0, code
    assert_includes out, "✓ Spent $25 from Transport: Allowance → Kuda  (entry #11)"
    assert_equal [ "POST", "/households/9/allowances", { member_id: 3, amount: "25", envelope_id: 2, note: "October" } ], client.requests.last

    code, _out, err = run_cli("allowance", "kuda", "25", client: client)
    assert_equal 2, code
    assert_match "--from ENVELOPE", err
  end

  test "envelopes order resolves names and PUTs the whole list" do
    @config.save(token: "dura_x", household_id: 9)
    ordered = [ 4, 3, 1, 2 ].map { |id| ENVELOPES.find { |e| e["id"] == id }.merge("balance" => "$0") }
    client = FakeClient.new(
      "GET /households/9/envelopes" => { "data" => ENVELOPES },
      "PUT /households/9/envelopes/order" => { "data" => ordered }
    )
    code, out, _err = run_cli("--human", "envelopes", "order", "gas", "airtime", "groceries", "2", client: client)
    assert_equal 0, code
    assert_equal [ "PUT", "/households/9/envelopes/order", { envelope_ids: [ 4, 3, 1, 2 ] } ], client.requests.last
    assert_includes out, "✓ New order:"
    assert_operator out.index("Gas"), :<, out.index("Groceries")

    code, _out, err = run_cli("envelopes", "order", client: client)
    assert_equal 2, code
    assert_match(/top to bottom/, err)
  end

  test "envelopes order: a stale list exits 1 with the server's message" do
    @config.save(token: "dura_x", household_id: 9)
    client = FakeClient.new("GET /households/9/envelopes" => { "data" => ENVELOPES })
    def client.put(*) = raise(Dura::ApiError.new(409, { "error" => { "code" => "arrangement_stale", "message" => "The envelopes changed. Here's the latest." } }))
    code, out, _err = run_cli("--json", "envelopes", "order", "gas", "airtime", client: client)
    assert_equal 1, code
    assert_equal "arrangement_stale", JSON.parse(out).dig("error", "code")
  end

  GROUPS = [
    { "id" => 7, "name" => "Bills", "position" => 1, "envelope_ids" => [ 4, 2 ], "envelope_count" => 2, "cash" => "$35.00" },
    { "id" => 8, "name" => "Kids", "position" => 2, "envelope_ids" => [], "envelope_count" => 0, "cash" => "$0.00" }
  ].freeze

  test "groups: list, add, rename, delete" do
    @config.save(token: "dura_x", household_id: 9)
    client = FakeClient.new(
      "GET /households/9/envelope_groups" => { "data" => GROUPS },
      "GET /households/9/envelopes" => { "data" => ENVELOPES },
      "POST /households/9/envelope_groups" => { "data" => { "id" => 9, "name" => "Fun" } },
      "PATCH /households/9/envelope_groups/7" => { "data" => { "id" => 7, "name" => "Monthly bills" } },
      "DELETE /households/9/envelope_groups/7" => { "data" => GROUPS.first.merge("deleted" => true, "ungrouped_envelope_ids" => [ 2, 4 ]) }
    )
    code, out, _err = run_cli("--human", "groups", client: client)
    assert_equal 0, code
    assert_includes out, "#7 Bills: 2 envelope(s), $35.00 — Gas, Transport"

    _code, out, _err = run_cli("--human", "groups", "add", "Fun", client: client)
    assert_equal [ "POST", "/households/9/envelope_groups", { name: "Fun" } ], client.requests.last
    assert_includes out, "✓ Added group Fun (#9)"

    run_cli("--human", "groups", "rename", "bills", "Monthly bills", client: client)
    assert_equal [ "PATCH", "/households/9/envelope_groups/7", { name: "Monthly bills" } ], client.requests.last

    _code, out, _err = run_cli("--human", "group", "delete", "bills", client: client)
    assert_equal [ "DELETE", "/households/9/envelope_groups/7", nil ], client.requests.last
    assert_includes out, "2 envelope(s) are ungrouped now; none were archived"
  end

  test "groups order sends the whole arrangement: groups in the new order, each keeping its envelopes" do
    @config.save(token: "dura_x", household_id: 9)
    client = FakeClient.new(
      "GET /households/9/envelope_groups" => { "data" => GROUPS },
      "GET /households/9/envelopes" => { "data" => ENVELOPES },
      "PUT /households/9/envelope_groups/order" => { "data" => { "groups" => GROUPS.reverse, "ungrouped_envelope_ids" => [ 1, 3 ] } }
    )
    code, out, _err = run_cli("--human", "groups", "order", "kids", "bills", client: client)
    assert_equal 0, code
    body = { groups: [ { id: 8, envelope_ids: [] }, { id: 7, envelope_ids: [ 4, 2 ] } ], ungrouped_envelope_ids: [ 1, 3 ] }
    assert_equal [ "PUT", "/households/9/envelope_groups/order", body ], client.requests.last
    assert_operator out.index("Kids"), :<, out.index("Bills")

    code, _out, err = run_cli("groups", "order", client: client)
    assert_equal 2, code
    assert_match(/every group/, err)
  end

  test "envelopes add/edit take --group and --no-group" do
    @config.save(token: "dura_x", household_id: 9)
    client = FakeClient.new(
      "GET /households/9/envelope_groups" => { "data" => GROUPS },
      "GET /households/9/envelopes" => { "data" => ENVELOPES },
      "POST /households/9/envelopes" => { "data" => { "id" => 10, "name" => "Rent", "kind" => "envelope" } },
      "PATCH /households/9/envelopes/4" => { "data" => ENVELOPES[3] }
    )
    run_cli("--human", "envelopes", "add", "Rent", "--group", "bills", client: client)
    assert_equal [ "POST", "/households/9/envelopes", { name: "Rent", group_id: 7 } ], client.requests.last
    run_cli("--human", "envelopes", "edit", "gas", "--no-group", client: client)
    assert_equal [ "PATCH", "/households/9/envelopes/4", { group_id: nil } ], client.requests.last
    run_cli("--human", "envelopes", "edit", "gas", "--group", "kids", client: client)
    assert_equal [ "PATCH", "/households/9/envelopes/4", { group_id: 8 } ], client.requests.last
  end

  test "the default household skips the private pocket" do
    @config.save(token: "dura_x")
    client = FakeClient.new(
      "GET /households" => { "data" => [ { "id" => 9, "name" => "Kitchen", "private" => false }, { "id" => 12, "name" => "Private", "private" => true } ] },
      "GET /households/9/ious" => { "data" => [] }
    )
    code, _out, _err = run_cli("--json", "ious", client: client)
    assert_equal 0, code
    assert_equal "/households/9/ious", client.requests.last[1]
  end

  test "API errors exit 1 and print the error body in JSON mode" do
    @config.save(token: "dura_x", household_id: 9)
    client = Object.new
    def client.get(*) = raise(Dura::ApiError.new(404, { "error" => { "code" => "not_found", "message" => "Not found." } }))
    code, out, _err = run_cli("--json", "ious", client: client)
    assert_equal 1, code
    assert_equal "not_found", JSON.parse(out).dig("error", "code")
  end

  test "income add needs a date, and says so as a usage error" do
    @config.save(token: "dura_x", household_id: 9)
    code, _out, err = run_cli("income", "add", "Salary", "1200", client: FakeClient.new({}))
    assert_equal 2, code
    assert_match(/Missing --on/, err)
  end

  test "income plan prints the plan figures and warns, never a balance" do
    @config.save(token: "dura_x", household_id: 9)
    client = FakeClient.new("GET /households/9/plan" => { "data" => {
      "month" => { "starts_on" => "2026-12-01", "ends_on" => "2026-12-31" },
      "expected_income" => { "expected" => "$200", "received" => "$0", "still_expected" => "$200" },
      "bills" => { "committed" => "$300", "still_due" => "$300" },
      "left_after_commitments" => "-$100", "plan_not_balance" => true,
      "warnings" => [ { "code" => "over_committed", "message" => "Bills are more than income." } ]
    } })
    code, out, _err = run_cli("--human", "income", "plan", client: client)
    assert_equal 0, code
    assert_match(/not a balance/, out)
    assert_match(/Left after commitments\s+-\$100/, out)
    assert_match(/Bills are more than income/, out)
  end

  test "income payday prints the suggested split" do
    @config.save(token: "dura_x", household_id: 9)
    client = FakeClient.new("GET /households/9/payday_plan" => { "data" => {
      "payday_on" => "2026-12-25", "allocated" => "$100", "unallocated" => "$0",
      "lines" => [ { "envelope_name" => "Groceries", "amount" => "$60", "reason" => "bill" },
                   { "envelope_name" => "Piggy bank", "amount" => "$40", "reason" => "piggy" } ]
    } })
    code, out, _err = run_cli("--human", "income", "payday", "100", client: client)
    assert_equal 0, code
    assert_match(/Payday plan for 2026-12-25/, out)
    assert_match(/Groceries\s+\$60\s+bill/, out)
    assert_equal [ "GET", "/households/9/payday_plan", { cash: "100" } ], client.requests.last
  end

  test "config file is private" do
    @config.save(token: "dura_secret", url: "https://dura.example")
    assert_equal "600", format("%o", File.stat(@config.path).mode & 0o777)
    assert_equal "https://dura.example", Dura::Config.new(@config.path)[:url]
  end

  private
    def with_env(vars)
      old = vars.keys.to_h { |k| [ k, ENV[k] ] }
      vars.each { |k, v| ENV[k] = v }
      yield
    ensure
      old.each { |k, v| ENV[k] = v }
    end
end
