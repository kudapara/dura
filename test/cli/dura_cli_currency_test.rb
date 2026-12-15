require "test_helper"
require "stringio"
load Rails.root.join("cli/dura").to_s unless defined?(Dura::CLI)

# The CLI and currencies: `exchange` needs two amounts or a rate the person
# gave (never a guess), and `table` prints each currency on its own line.
class DuraCliCurrencyTest < ActiveSupport::TestCase
  ENVELOPES = [
    { "id" => 1, "name" => "Groceries", "kind" => "envelope", "currency_code" => "USD" },
    { "id" => 2, "name" => "ZiG transport", "kind" => "envelope", "currency_code" => "ZWG" },
    { "id" => 5, "name" => "Piggy bank", "kind" => "piggy", "currency_code" => "USD" }
  ].freeze

  class FakeClient
    attr_reader :requests

    def initialize(responses) = (@responses = responses; @requests = [])
    def get(path, query = {}) = respond("GET", path, query)
    def post(path, body = {}, files: nil) = respond("POST", path, body)

    def respond(method, path, payload)
      @requests << [ method, path, payload ]
      @responses.fetch("#{method} #{path}") { raise "unexpected #{method} #{path}" }
    end
  end

  setup do
    @dir = Dir.mktmpdir
    @config = Dura::Config.new(File.join(@dir, "config.json"))
    @config.save(token: "dura_x", household_id: 9)
  end

  teardown { FileUtils.remove_entry(@dir) }

  def run_cli(*argv, client:)
    out, err = StringIO.new, StringIO.new
    cli = Dura::CLI.new(argv, out: out, err: err, config: @config)
    cli.instance_variable_set(:@client, client)
    [ cli.run, out.string, err.string ]
  end

  def exchange_client
    FakeClient.new(
      "GET /households/9/envelopes" => { "data" => ENVELOPES },
      "POST /households/9/exchanges" => { "data" => { "entry" => { "id" => 12, "summary" => "Changed $1 to ZiG30" },
        "envelopes" => [ { "name" => "ZiG transport", "kind" => "envelope", "balance" => "ZiG30" } ] } }
    )
  end

  test "exchange posts both amounts and prints the summary" do
    client = exchange_client
    code, out, err = run_cli("--human", "exchange", "groceries", "zig", "1", "30", "--note", "Street", client: client)
    assert_equal 0, code, err
    assert_includes out, "✓ Changed $1 to ZiG30  (entry #12)"
    assert_includes out, "ZiG transport: ZiG30 in cash"
    assert_equal({ from_envelope_id: 1, to_envelope_id: 2, from_amount: "1", to_amount: "30", note: "Street" }, client.requests.last.last)
  end

  test "exchange takes a rate the person gave instead of the second amount" do
    client = exchange_client
    code, = run_cli("exchange", "groceries", "zig", "10", "--rate", "32", client: client)
    assert_equal 0, code
    assert_equal({ from_envelope_id: 1, to_envelope_id: 2, from_amount: "10", rate: "32" }, client.requests.last.last)
  end

  test "exchange refuses to guess when neither the amount nor a rate is given" do
    code, _out, err = run_cli("exchange", "groceries", "zig", "10", client: exchange_client)
    assert_equal 2, code
    assert_match "Say what you got, or the rate", err
  end

  test "table prints a line per currency and the ≈ line when there is more than one" do
    data = {
      "name" => "Kitchen", "month" => { "starts_at" => "2026-12-01T00:00:00+02:00" },
      "totals" => { "cash_in_envelopes" => "$100", "piggy" => "$40", "spent_this_month" => "$5" },
      "totals_by_currency" => [
        { "currency_code" => "USD", "cash_in_envelopes" => "$100", "spent_this_month" => "$5" },
        { "currency_code" => "ZWG", "cash_in_envelopes" => "ZiG30", "spent_this_month" => "ZiG10" }
      ],
      "approximate_home_total" => { "text" => "≈ $101 (ZiG at 30 per $1, set 11 Dec)" },
      "envelopes" => [], "ious" => [], "receipts_to_check" => 0
    }
    code, out, = run_cli("--human", "table", client: FakeClient.new("GET /households/9" => { "data" => data }))
    assert_equal 0, code
    assert_includes out, "USD: cash in envelopes $100 · spent $5 this month"
    assert_includes out, "ZWG: cash in envelopes ZiG30 · spent ZiG10 this month"
    assert_includes out, "≈ $101 (ZiG at 30 per $1, set 11 Dec)"
    assert_not_includes out, "Cash in envelopes $100 · piggy"
  end
end
