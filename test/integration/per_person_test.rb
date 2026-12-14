require "test_helper"
require "stringio"
load Rails.root.join("cli/dura").to_s unless defined?(Dura::CLI)

# Per-person bills and envelopes on the web, over the API and from the CLI:
# whose a bill is (and its shares), the member filter (remembered per person),
# paid-by, envelope keepers, reminder and calendar scopes, and tenancy: another
# household's people can't be named, and ownership never hides or locks an
# envelope from a member.
class PerPersonTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 2, 12)
    @alex = create_user("Alex")
    @household = create_household(user: @alex, name: "Moyo family")
    @sam = create_user("Sam")
    @household.memberships.create!(user: @sam, role: "member")
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
    cash_in!(@household, { @groceries => 100_000, @transport => 20_000 })

    @outsider = create_user("Outsider")
    @theirs = create_household(user: @outsider, name: "Other family")
  end

  teardown { travel_back }

  def add_bill(name, amount_cents, responsibility = nil)
    Bills::Create.call(household: @household, user: @alex, responsibility: responsibility,
      attributes: { name: name, amount_cents: amount_cents, due_on: Date.new(2026, 12, 20), repeat: "monthly", envelope_id: @groceries.id })
  end

  # --- Web -------------------------------------------------------------------

  test "add a bill that is one member's, with custom shares, and see who pays it" do
    sign_in_as @alex
    get new_bill_path
    assert_select "legend", "Who pays it?"
    assert_select "input[name='bill[member_ids][]']", 2

    post bills_path, params: { bill: { name: "Phone", amount: "60", due_on: "2026-12-20", repeat: "monthly",
      envelope_id: @groceries.id, split: "equal", member_ids: [ @sam.id ] } }
    assert_redirected_to bills_path
    phone = @household.bills.find_by!(name: "Phone")
    assert_equal [ "equal", [ @sam.id ] ], [ phone.split, phone.shares.map(&:user_id) ]

    post bills_path, params: { bill: { name: "School", amount: "100", due_on: "2026-12-20", repeat: "monthly",
      envelope_id: @groceries.id, split: "custom", shares: { @alex.id => "70", @sam.id => "20" } } }
    assert_response :unprocessable_entity
    assert_match "add up to $90.00, not $100.00", response.body
    assert_nil @household.bills.find_by(name: "School")

    post bills_path, params: { bill: { name: "School", amount: "100", due_on: "2026-12-20", repeat: "monthly",
      envelope_id: @groceries.id, split: "custom", shares: { @alex.id => "70", @sam.id => "30" } } }
    school = @household.bills.find_by!(name: "School")
    get bill_path(school)
    assert_select ".bill-whose", text: /Who pays it\s*Alex \$70\.00 · Sam \$30\.00/

    # Editing without the split fields (an older form) leaves it alone.
    patch bill_path(phone), params: { bill: { name: "Phone contract" } }
    assert_equal "equal", phone.reload.split
  end

  test "existing bills stay everyone's with no change until edited" do
    rent = @household.bills.create!(name: "Rent", amount_cents: 30_000, due_on: Date.new(2026, 12, 20),
      repeat: "monthly", envelope: @groceries, created_by: @alex)
    sign_in_as @alex
    get bills_path
    assert_select ".bill-row", text: /Rent/
    assert_select ".bill-row .whose", 0
    get edit_bill_path(rent)
    assert_select "#bill_split_everyone[checked]"
  end

  test "the bills member filter: chips, per-person figures, the month bar, remembered per person" do
    add_bill("Rent", 10_000)
    phone = add_bill("Phone", 6_000, { split: "equal", user_ids: [ @sam.id ] })
    Bills::Pay.call(household: @household, user: @alex, occurrence_id: phone.occurrences.first.id)

    sign_in_as @sam
    get bills_path
    assert_select ".member-chips .chip", 3
    assert_select ".member-chips .chip.on", "All"
    assert_select ".member-chips .chip", text: "AAlex" # avatar initial + name
    assert_select ".member-bar i", 2 # Alex's paid part and what is left
    assert_select ".member-legend", text: /Alex \$60\.00 · \$100\.00 to go/
    assert_select ".bill-row .paid-avatars", text: /paid by\s*A\s*Alex/

    get bills_path(member: "mine")
    assert_select ".member-chips .chip.on", "Mine"
    assert_select ".bill-totals .stat", text: /Your share\s*\$110\.00/
    assert_select ".bill-totals .stat", text: /Paid by you\s*\$0\.00/
    assert_select ".bill-totals .stat.due", text: /Still due\s*\$50\.00/
    assert_equal "mine", @household.memberships.find_by!(user: @sam).member_filter

    get bills_path # remembered
    assert_select ".member-chips .chip.on", "Mine"

    get bills_path(member: @alex.id)
    assert_select ".bill-totals .stat", text: /Alex's share\s*\$50\.00/
    assert_select ".bill-totals .stat", text: /Paid by Alex\s*\$60\.00/
    assert_select ".bill-row", text: /Phone/, count: 1 # Alex paid towards it

    # Another household's person can't be picked: it reads as everyone.
    get bills_path(member: @outsider.id)
    assert_select ".member-chips .chip.on", "All"
    assert_equal "all", @household.memberships.find_by!(user: @sam).member_filter
  end

  test "the table strip shows the signed-in member's share of what is due this week" do
    travel_to Time.zone.local(2026, 12, 17, 12)
    add_bill("Rent", 10_001)
    sign_in_as @alex
    get root_path
    assert_select "#bills_strip .mine", "Your share still due: $50.01"
  end

  test "envelope keepers: set one, see the avatar, filter the table with per-person totals" do
    sign_in_as @alex
    get edit_envelope_path(@groceries)
    assert_select "select[name='envelope[owner_id]'] option", 3 # everyone's + 2 members
    patch envelope_path(@groceries), params: { envelope: { owner_id: @sam.id } }
    assert_equal @sam, @groceries.reload.owner
    spend!(@household, @groceries, 2_500)

    get root_path(member: @sam.id)
    assert_select ".member-chips .chip.on", text: "SSam" # avatar initial + name
    assert_select "section.tbl .slot", 1
    assert_select "section.tbl .slot[data-owner='#{@sam.id}'] .keeper .avatar", "S"
    assert_select ".member-totals", text: /Cash \$975.*Budget \$120.*Spent this month \$25/m

    get root_path(member: "mine")
    assert_select "section.tbl .slot", 0
    assert_select ".tgroups-empty", text: /No envelopes are yours yet/

    get root_path(member: "all")
    assert_select "section.tbl .slot", @household.envelopes.spendable.count

    # Groups style keeps working with the filter on, with its own totals ids.
    group = @household.envelope_groups.create!(name: "Food", position: 0)
    @groceries.update!(envelope_group: group)
    @alex.update!(table_style: "groups")
    get root_path(member: @sam.id)
    assert_select "details.tsec", 1
    assert_select "##{ActionView::RecordIdentifier.dom_id(group, :totals)}_member", text: /1 envelope/
    assert_select "##{ActionView::RecordIdentifier.dom_id(group, :totals)}", 0
  end

  test "a keeper is a label: Alex still sees and spends from Sam's envelope" do
    @groceries.update!(owner: @sam)
    sign_in_as @alex
    get envelope_path(@groceries)
    assert_response :success
    post envelope_spends_path(@groceries), params: { spend: { amount: "10" } }
    assert_equal 99_000, @groceries.reload.balance_cents
  end

  test "web: another household's person can't keep an envelope or share a bill" do
    sign_in_as @alex
    patch envelope_path(@groceries), params: { envelope: { owner_id: @outsider.id } }
    assert_response :unprocessable_entity
    assert_nil @groceries.reload.owner_id

    post bills_path, params: { bill: { name: "Sneaky", amount: "10", due_on: "2026-12-20", repeat: "none",
      envelope_id: @groceries.id, split: "equal", member_ids: [ @outsider.id ] } }
    assert_response :unprocessable_entity
    assert_nil @household.bills.find_by(name: "Sneaky")
  end

  test "settings: reminder scope and calendar scope are per household" do
    sign_in_as @sam
    patch bill_reminders_path, params: { scope: "all" }
    assert_equal "all", @household.memberships.find_by!(user: @sam).bill_reminder_scope
    patch calendar_feed_path, params: { scope: "mine" }
    membership = @household.memberships.find_by!(user: @sam)
    assert_equal [ "mine", false ], [ membership.calendar_scope, membership.calendar_show_amounts ]
  end

  test "a private pocket shows no member filter and no keeper choice" do
    sign_in_as @alex
    get pocket_path
    get root_path
    assert_select ".member-chips", 0
    get new_envelope_path
    assert_select "select[name='envelope[owner_id]']", 0
  end

  # --- API -------------------------------------------------------------------

  def api(method, path, params: nil, user: @alex)
    token = Session.issue_token!(user: user, name: "agent").token
    send(method, "/api/v1/households/#{@household.id}#{path}", params: params, as: params && :json,
      headers: { "Authorization" => "Bearer #{token}", "Idempotency-Key" => (SecureRandom.uuid unless method == :get) }.compact)
    response.parsed_body
  end

  test "API: create bills with a split, read per-person figures and filter by member" do
    body = api(:post, "/bills", params: { name: "Phone", amount: "60", due_on: "2026-12-20", envelope_id: @groceries.id,
      repeat: "monthly", split: "equal", member_ids: [ "me" ] }, user: @sam)
    assert_response :created, body.inspect
    assert_equal "equal", body.dig("data", "split")
    assert_equal [ { "user_id" => @sam.id, "first_name" => "Sam", "share_cents" => 6_000, "share" => "$60.00" } ], body.dig("data", "responsible")

    body = api(:post, "/bills", params: { name: "School", amount: "100", due_on: "2026-12-20", envelope_id: @groceries.id,
      split: "custom", shares: [ { user_id: @alex.id, amount: "70" }, { user_id: @sam.id, amount_cents: 2_000 } ] })
    assert_response :unprocessable_entity
    assert_match "add up to $90.00, not $100.00", body.dig("error", "message")

    body = api(:post, "/bills", params: { name: "School", amount: "100", due_on: "2026-12-20", envelope_id: @groceries.id,
      split: "custom", shares: [ { user_id: @alex.id, amount: "70" }, { user_id: @sam.id, amount_cents: 3_000 } ] })
    assert_response :created
    school = body["data"]

    occurrence = api(:get, "/bills/#{school["id"]}")["data"]["occurrences"].first
    paid = api(:post, "/bills/#{school["id"]}/occurrences/#{occurrence["id"]}/pay", params: { amount: "40" }, user: @sam)
    assert_equal({ "id" => @sam.id, "first_name" => "Sam" }, paid.dig("data", "occurrence", "payments", 0, "paid_by"))
    assert_equal [ [ @alex.id, 7_000, 6_000 ], [ @sam.id, 3_000, 0 ] ],
      paid.dig("data", "occurrence", "shares").map { [ it["user_id"], it["share_cents"], it["still_due_cents"] ] }

    month = api(:get, "/bills")["data"]
    assert_nil month["member_id"]
    assert_equal 16_000, month.dig("totals", "committed_cents")
    assert_equal [ [ @alex.id, 7_000, 0, 6_000 ], [ @sam.id, 9_000, 4_000, 6_000 ] ],
      month["members"].map { [ it["user_id"], it["committed_cents"], it["paid_cents"], it["still_due_cents"] ] }

    mine = api(:get, "/bills?member=me", user: @sam)["data"]
    assert_equal @sam.id, mine["member_id"]
    assert_equal [ 9_000, 4_000, 6_000 ], mine["totals"].values_at("committed_cents", "paid_cents", "still_due_cents")
    assert_equal %w[Phone School], mine["bills"].map { it["name"] }.sort

    api(:get, "/bills?member=#{@outsider.id}")
    assert_response :not_found
  end

  test "API: another household's person can't be named in a split or as a keeper" do
    api(:post, "/bills", params: { name: "X", amount: "10", due_on: "2026-12-20", envelope_id: @groceries.id,
      split: "equal", member_ids: [ @outsider.id ] })
    assert_response :not_found
    api(:patch, "/envelopes/#{@groceries.id}", params: { owner_id: @outsider.id })
    assert_response :not_found
    assert_nil @groceries.reload.owner_id
    assert_equal 0, @household.bills.count
  end

  test "API: envelope owner, the owner filter and per-person totals on the table" do
    body = api(:patch, "/envelopes/#{@groceries.id}", params: { owner_id: "me" }, user: @sam)
    assert_equal [ @sam.id, "Sam" ], body["data"].values_at("owner_id", "owner_name")

    assert_equal [ @groceries.id ], api(:get, "/envelopes?owner=#{@sam.id}")["data"].map { it["id"] }
    assert_equal [], api(:get, "/envelopes?owner=me")["data"]
    assert_not_includes api(:get, "/envelopes?owner=everyone")["data"].map { it["id"] }, @groceries.id

    table = api(:get, "")["data"]
    sam = table["envelope_totals_by_member"].find { it["user_id"] == @sam.id }
    assert_equal [ 100_000, 12_000, 0 ], sam.values_at("cash_cents", "monthly_budget_cents", "spent_this_month_cents")
    assert table["envelope_totals_by_member"].last["everyone"]

    api(:patch, "/envelopes/#{@groceries.id}", params: { owner_id: nil })
    assert_nil @groceries.reload.owner_id
    api(:patch, "/envelopes/#{@household.piggy.id}", params: { owner_id: @alex.id })
    assert_response :unprocessable_entity
  end

  test "API: reminder and calendar scopes" do
    token = Session.issue_token!(user: @sam, name: "agent").token
    patch "/api/v1/reminder_settings", params: { scope: "all", household_id: @household.id }, as: :json,
      headers: { "Authorization" => "Bearer #{token}" }
    assert_response :success
    assert_includes response.parsed_body.dig("data", "scopes"), { "household_id" => @household.id, "scope" => "all" }
    patch "/api/v1/reminder_settings", params: { scope: "all", household_id: @theirs.id }, as: :json,
      headers: { "Authorization" => "Bearer #{token}" }
    assert_response :not_found

    feed = api(:patch, "/calendar_feed", params: { scope: "mine" }, user: @sam)
    assert_equal [ "mine", false ], feed["data"].values_at("scope", "show_amounts")
    api(:patch, "/calendar_feed", params: { scope: "ours" }, user: @sam)
    assert_response :bad_request
  end

  # --- CLI -------------------------------------------------------------------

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

  def dura(user, *argv)
    Dir.mktmpdir do |dir|
      out, err = StringIO.new, StringIO.new
      config = Dura::Config.new(File.join(dir, "c.json"))
      config.save(token: "x", household_id: @household.id)
      cli = Dura::CLI.new([ "--human", *argv ], out: out, err: err, config: config)
      cli.instance_variable_set(:@client, SessionClient.new(self, Session.issue_token!(user: user, name: "cli").token))
      [ cli.run, out.string, err.string ]
    end
  end

  test "CLI: bills --mine/--share, bills --member, envelopes --owner, reminders and calendar scope" do
    code, out, err = dura(@sam, "bills", "add", "Phone", "60", "--due", "2026-12-20", "--envelope", "groceries", "--mine")
    assert_equal 0, code, err
    assert_match "Added Phone", out
    assert_equal [ @sam.id ], @household.bills.find_by!(name: "Phone").shares.map(&:user_id)

    code, _out, err = dura(@alex, "bills", "add", "School", "100", "--due", "2026-12-20", "--envelope", "groceries",
      "--share", "alex=70", "--share", "sam=30")
    assert_equal 0, code, err
    assert_equal [ 7_000, 3_000 ], @household.bills.find_by!(name: "School").shares.map(&:share_cents)

    code, out, = dura(@alex, "bills", "pay", "Phone")
    assert_equal 0, code
    code, out, = dura(@sam, "bills", "--member", "me")
    assert_equal 0, code
    assert_match "for Sam: $90.00 share, $0.00 paid, $30.00 still due", out
    code, out, = dura(@sam, "bills")
    assert_match "Paid by: Alex $60.00 · Sam $0.00 · $100.00 to go", out
    assert_match "paid by Alex", out

    code, out, err = dura(@alex, "envelopes", "edit", "groceries", "--owner", "sam")
    assert_equal 0, code, err
    assert_equal @sam, @groceries.reload.owner
    code, out, = dura(@alex, "envelopes", "--owner", "sam")
    assert_match "Groceries", out
    assert_match "Sam's", out
    assert_no_match "Transport", out

    assert_equal 0, dura(@sam, "reminders", "bills", "all").first
    assert_equal "all", @household.memberships.find_by!(user: @sam).bill_reminder_scope
    code, out, = dura(@sam, "calendar", "bills", "mine")
    assert_equal 0, code
    assert_match "only your bills", out
  end
end
