require "test_helper"
require "stringio"
load Rails.root.join("cli/dura").to_s unless defined?(Dura::CLI)

# `dura mukando …` end to end (tmp/BRIEF.md M15): the real CLI code talking to
# the real API through this integration session, so parity with the web is
# proven by the same services, not by a fake server.
class MukandoCliTest < ActionDispatch::IntegrationTest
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
    travel_to Time.zone.local(2026, 11, 10, 12)
    @group, @u = mukando_group!(%w[Chipo Tsitsi Rudo])
    @chipo, @tsitsi, @rudo = @u.values_at("Chipo", "Tsitsi", "Rudo")
    @cycle = start_cycle!(@group, @chipo, order: [ @tsitsi, @chipo, @rudo ].map { mem(@group, it).id })
    @tokens = @u.transform_values { Session.issue_token!(user: it, name: "cli").token }
    @dir = Dir.mktmpdir
  end

  teardown do
    travel_back
    FileUtils.remove_entry(@dir)
  end

  def dura(who, *argv, json: false)
    out, err = StringIO.new, StringIO.new
    config = Dura::Config.new(File.join(@dir, "#{who}.json"))
    config.save(token: "x")
    cli = Dura::CLI.new([ (json ? "--json" : "--human"), *argv ], out: out, err: err, config: config)
    cli.instance_variable_set(:@client, SessionClient.new(self, @tokens.fetch(who)))
    code = cli.run
    [ code, out.string, err.string ]
  end

  def ok!(who, *argv, **opts)
    code, out, err = dura(who, *argv, **opts)
    assert_equal 0, code, "dura #{argv.join(" ")}: #{err}#{out}"
    out
  end

  test "the keeper adds a place and records by name; the member sees it waiting and confirms it" do
    out = ok!("Chipo", "mukando")
    assert_match "Sisters circle (you keep the book): 3 members, pool $0.00", out
    assert_match "Cycle 1, month 1 of 3: $120.00 a month on day 5", out

    code, _, err = dura("Chipo", "mukando", "places", "add", "Rudo", "0772", "123", "456", "--holder", "Rudo", "--kind", "account")
    assert_equal 1, code
    assert_match "Don't enter full account, card or phone numbers.", err
    assert_match "✓ Added:", ok!("Chipo", "mukando", "places", "add", "Chipo", "cash", "--holder", "Chipo")

    code, _, err = dura("Chipo", "mukando", "record", "contribution", "tsitsi", "--into", "chipo cash")
    assert_equal 2, code
    assert_match "Say which month: --month N.", err

    out = ok!("Chipo", "mukando", "record", "contribution", "tsitsi", "--month", "1", "--into", "chipo cash", "--date", "2026-11-05")
    assert_match "✓ Tsitsi paid in for month 1: $120.00", out
    assert_match "It counts once Tsitsi confirms.", out
    assert_match "Chipo cash (cash, Chipo): $0.00 (+$120.00 waiting)", out

    code, _, err = dura("Tsitsi", "mukando", "record", "payout", "--month", "1", "--from", "chipo cash")
    assert_equal 1, code
    assert_match "Only the keeper of Sisters circle can do that.", err

    out = ok!("Tsitsi", "mukando", "waiting")
    cid = out[/Confirmation #(\d+)/, 1]
    assert_match "(Sisters circle): ", out
    assert_match "Tsitsi paid in for month 1", out
    code, _, err = dura("Tsitsi", "mukando", "dispute", cid)
    assert_equal 2, code
    assert_match "Say what's wrong", err
    assert_match "✓ Confirmed: Tsitsi paid in for month 1.", ok!("Tsitsi", "mukando", "confirm", cid)
    assert_match "Nothing is waiting for you.", ok!("Tsitsi", "mukando", "waiting")

    out = ok!("Tsitsi", "mukando", "show")
    assert_match "Sisters circle: keeper Chipo, pool $120.00", out
    assert_match "This month (1, 2026-11-05): pot for Tsitsi $100.00", out
    assert_match "· Loans from the pool: 10% of the amount borrowed, charged once, repaid by the end of the cycle.", out
    assert_match "Paid in $120.00", ok!("Tsitsi", "mukando", "position")
    assert_match "Month 3 (2027-01-05): Rudo", ok!("Rudo", "mukando", "rotation")
    assert_match "[confirmed]", ok!("Rudo", "mukando", "book")

    json = JSON.parse(ok!("Rudo", "mukando", "book", json: true))
    assert_equal [ "contribution" ], json["data"].map { it["kind"] }
    assert json.dig("meta", "records_only").start_with?("Dura only keeps your group's records.")
  end

  test "a loan: --check shows the L-1 lines and Legal's warning without recording; then recorded and repaid" do
    cash = location!(@group, @chipo, @chipo, "Chipo cash")
    [ @chipo, @tsitsi, @rudo ].each { |u| e = contribute!(@group, @chipo, u, 0, cash); confirm!(e, u) if e.pending? }

    out = nil
    assert_no_difference("Mukando::Loan.count") { out = ok!("Chipo", "mukando", "record", "loan", "rudo", "60", "--from", "chipo cash", "--check") }
    assert_match "Check the loan (nothing recorded yet):", out
    assert_match "Money lent $60.00 · Amount paid to borrower $60.00 · Interest rate (flat) 10%, about", out
    assert_match "repaid by 5 Jan 2027. Zimbabwe's law limits interest on any loan", out

    out = ok!("Chipo", "mukando", "record", "loan", "rudo", "60", "--from", "chipo cash")
    assert_match "✓ Loan to Rudo: $60.00", out
    confirm!(Mukando::Loan.last.disbursement, @rudo)
    out = ok!("Chipo", "mukando", "record", "repayment", "rudo", "20", "--into", "chipo cash")
    assert_match "✓ Rudo repaid her loan: $20.00", out
    assert_match "open, $66.00 left to repay by 2027-01-05", ok!("Rudo", "mukando", "loans")
  end

  test "swap, keeper offer and share-out by CLI; several groups need --group" do
    out = ok!("Rudo", "mukando", "swap", "chipo")
    swap_id = out[/swap #(\d+)/, 1]
    assert_match "Nothing changes until she agrees.", out
    assert_match "✓ Swapped: Rudo and Chipo have changed months.", ok!("Chipo", "mukando", "swap", "accept", swap_id)

    assert_match "You stay the keeper until she accepts.", ok!("Chipo", "mukando", "keeper", "tsitsi")
    assert_match "Keeper: Tsitsi", ok!("Tsitsi", "mukando", "keeper", "accept")

    assert_match "Share-out of cycle 1 if it ended today (final from 2027-01-05)", ok!("Tsitsi", "mukando", "share-out")
    code, _, err = dura("Tsitsi", "mukando", "share-out", "finalise")
    assert_equal 1, code
    assert_match "The share-out can be finalised from 5 Jan 2027.", err

    other = Mukando::CreateGroup.call(user: @rudo, name: "Church ladies", contribution_day: 10, closed_circle: true, group_consent: true)
    code, _, err = dura("Rudo", "mukando", "show")
    assert_equal 2, code
    assert_match "You're in several savings groups", err
    assert_match "Church ladies: keeper Rudo", ok!("Rudo", "mukando", "--group", "church", "show")
    assert_match "Sisters circle: keeper Tsitsi", ok!("Rudo", "mukando", "show", "--group", @group.id.to_s)
    assert other.persisted?
  end
end
