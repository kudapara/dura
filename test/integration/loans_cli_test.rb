require "test_helper"
require "stringio"
load Rails.root.join("cli/dura").to_s unless defined?(Dura::CLI)

# The `dura` loan commands end to end (tmp/BRIEF.md N13): the real CLI code
# talking to the real API through this integration session, so parity with
# the web is proven by the same services, not by a fake server.
class LoansCliTest < ActionDispatch::IntegrationTest
  # Dura::Client's interface, served by the integration session.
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
    travel_to Time.zone.local(2026, 10, 28, 12)
    @household = create_household(user: create_user("Rudo"), name: "Moyo family", goal_cents: 300_000)
    @rudo = owner_of(@household)
    @tendai = create_user("Tendai")
    @household.memberships.create!(user: @tendai, role: "member")
    @piggy = @household.piggy
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @piggy => 250_000, @groceries => 20_000 })
    @tokens = { rudo: Session.issue_token!(user: @rudo, name: "cli").token, tendai: Session.issue_token!(user: @tendai, name: "cli").token }
    @dir = Dir.mktmpdir
  end

  teardown do
    travel_back
    FileUtils.remove_entry(@dir)
  end

  def dura(who, *argv, json: false)
    out, err = StringIO.new, StringIO.new
    config = Dura::Config.new(File.join(@dir, "#{who}.json"))
    config.save(token: "x", household_id: @household.id)
    cli = Dura::CLI.new([ (json ? "--json" : "--human"), *argv ], out: out, err: err, config: config)
    cli.instance_variable_set(:@client, SessionClient.new(self, @tokens.fetch(who)))
    code = cli.run
    [ code, out.string, err.string ]
  end

  test "ask, approve, repay from the pocket, read the loan: the whole personal loan by CLI" do
    # Asked in September, so the 1 Oct start is allowed (N22) and is behind now.
    code, out, err = back_then(Time.zone.local(2026, 9, 20, 12)) { dura(:tendai, "loans", "ask", "2000", "--months", "12", "--rate", "10", "--start", "2026-10-01", "New", "phone") }
    assert_equal 0, code, err
    assert_match "Asked. Nothing leaves the piggy", out
    assert_match "Money lent $2,000.00 · Amount paid to borrower $2,000.00 · Interest rate (flat) 10%, about 18% a year (APR)", out
    assert_match "That's about 18% a year. Zimbabwe's law limits interest on any loan, even between family, to 5% a year at present. " \
      "Interest above that can't be enforced, and the borrower can claim back what was paid above it for two years. " \
      "You can still go ahead: the rate is your household's own agreement. Dura doesn't set or advise on rates.", out
    loan = Loan.last
    assert_equal [ "personal", 200_000, 1_000, "New phone" ], [ loan.kind, loan.principal_cents, loan.rate_bps, loan.purpose ]

    code, _out, err = dura(:tendai, "loans", "approve", "phone")
    assert_equal 1, code
    assert_match "another member approves it", err

    code, out, = dura(:rudo, "loans", "approve", "phone", "--note", "Sure")
    assert_equal 0, code
    assert_match "Approved. $2,000.00 left the piggy.", out

    code, out, = dura(:rudo, "table")
    assert_match "Lent out from the piggy $2,200.00, coming back", out

    code, out, err = dura(:tendai, "loans", "repay", "phone", "--from", "spending")
    assert_equal 0, code, err
    assert_match "Tendai repaid the piggy: New phone, 1 of 12", out
    assert_match "$2,016.67 left on New phone.", out

    code, out, = dura(:rudo, "loan", loan.id.to_s)
    assert_equal 0, code
    assert_match "✓  1. 2026-10-01", out
    assert_match "Tendai repaid $183.33 — New phone, 1 of 12", out
    assert_match "You can: forgive, skip, reschedule", out

    code, out, = dura(:rudo, "loans", "--status", "open", json: true)
    assert_equal [ loan.id ], JSON.parse(out)["data"].map { it["id"] }
  end

  test "joint loan: ask --joint --into, cash-in --repay, skip, reschedule, forgive" do
    code, _out, err = dura(:rudo, "loans", "ask", "300", "--months", "3", "--joint", "Date night")
    assert_equal 2, code
    assert_match "--into ENVELOPE", err

    assert_equal 0, back_then(Time.zone.local(2026, 9, 20, 12)) { dura(:rudo, "loans", "ask", "300", "--months", "3", "--joint", "--into", "groc", "--start", "2026-10-01", "Date night") }.first
    assert_equal 0, dura(:tendai, "loans", "approve", "date").first
    loan = Loan.last
    assert loan.open?

    code, out, = dura(:rudo, "table")
    assert_match "Due now: repay piggy $100.00 for Date night", out

    code, out, err = dura(:rudo, "cash-in", "150", "--split", "groceries=50", "--repay", "date=100")
    assert_equal 0, code, err
    assert_match "Repaid $100.00 on Date night: $200.00 left", out

    code, _out, err = dura(:rudo, "loans", "repay", "date", "50")
    assert_equal 2, code
    assert_match "--from ENVELOPE", err

    assert_equal 0, dura(:rudo, "loans", "skip", "date").first
    code, out, = dura(:rudo, "loans", "reschedule", "date", "4", "--start", "2026-11-01")
    assert_equal 0, code
    assert_match "New plan. The total is the same: $300.00.", out
    assert_equal 5, loan.instalments.count, "1 paid + 4 new"

    code, _out, err = dura(:rudo, "loans", "forgive", "date", "200")
    assert_equal 1, code
    assert_match "Only someone other than the member who asked for it", err
    code, out, = dura(:tendai, "loans", "forgive", "date", "200", "--note", "On us")
    assert_equal 0, code
    assert_match "Nothing is left: the loan is closed.", out
    assert loan.reload.closed?
  end

  test "decline and cancel" do
    code, out, = dura(:tendai, "loans", "ask", "50", "--months", "1", "Bus fare")
    assert_equal 0, code
    assert_match "Interest rate (flat) 0% (no interest)\n", out
    assert_no_match(/APR/, out)
    code, out, = dura(:rudo, "loans", "decline", "bus", "--note", "Walk")
    assert_equal 0, code
    assert_match "Declined. Nothing moved.", out

    dura(:tendai, "loans", "ask", "60", "--months", "1", "Shoes")
    code, out, = dura(:tendai, "loans", "cancel", "shoes")
    assert_equal 0, code
    assert_match "Request cancelled", out
    assert_equal %w[cancelled declined], Loan.order(:id).pluck(:status).sort
  end
end
