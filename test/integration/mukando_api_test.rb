require "test_helper"

# Mukando over the API (tmp/BRIEF.md M15; Legal C-1, C-8, C-9): the same
# services as the web, Idempotency-Key on every write, groups only through
# the token user's own active membership (404 otherwise), keeper-only record
# actions, first names only, and the T-2 words on every answer.
class MukandoApiTest < ActionDispatch::IntegrationTest
  RECORDS_ONLY = "Dura only keeps your group's records. Your money stays with your members: Dura never holds or moves it."

  setup do
    travel_to Time.zone.local(2026, 11, 10, 12)
    @group, @u = mukando_group!(%w[Chipo Tsitsi Rudo])
    @chipo, @tsitsi, @rudo = @u.values_at("Chipo", "Tsitsi", "Rudo")
    # Tsitsi month 1 (5 Nov), Chipo month 2, Rudo month 3 (5 Jan 2027).
    @cycle = start_cycle!(@group, @chipo, order: [ @tsitsi, @chipo, @rudo ].map { mem(@group, it).id })
    @cash = location!(@group, @chipo, @chipo, "Chipo cash")
    @tokens = @u.transform_values { Session.issue_token!(user: it, name: "agent").token }
  end

  teardown { travel_back }

  def api(method, path, as: "Chipo", params: nil, key: nil)
    headers = { "Authorization" => "Bearer #{@tokens.fetch(as)}" }
    headers["Idempotency-Key"] = key if key
    send(method, "/api/v1/mukando#{path}", params: params, headers: headers, as: params && :json)
    body = response.parsed_body
    assert_equal RECORDS_ONLY, body.dig("meta", "records_only"), "T-2 on every answer" if response.successful?
    assert_no_match(/@example\.test/, response.body, "M11: never an email address")
    body
  end

  def g(path = "") = "/groups/#{@group.id}#{path}"
  def mid(user) = mem(@group, user).id

  test "reads: my groups, the group home, my position, the rotation, the book, places; first names only" do
    contribute!(@group, @chipo, @tsitsi, 0, @cash)

    list = api(:get, "/groups", as: "Tsitsi")
    assert_response :success
    assert_equal [ "Sisters circle" ], list["data"].map { it["name"] }
    assert_equal 1, list.dig("meta", "waiting_for_you")
    brief = list["data"].first
    assert_equal({ "id" => mid(@chipo), "first_name" => "Chipo" }, brief["keeper"])
    assert_equal({ "member_id" => mid(@tsitsi), "keeper" => false }, brief["you"])
    assert_equal [ 10_000, 2_000, "10%", 3 ], brief["cycle"].values_at("round_cents", "savings_cents", "loan_charge", "months")
    assert_includes brief["cycle"]["rules"], "3 months, one for each member, from 5 Nov 2026 to 5 Jan 2027."
    assert_includes brief["cycle"]["rules"], "Loans from the pool: 10% of the amount borrowed, charged once, repaid by the end of the cycle."
    assert_equal [ 0, 12_000 ], brief["pool"].values_at("total_cents", "waiting_cents")

    home = api(:get, g, as: "Tsitsi")["data"]
    assert_equal %w[Chipo Tsitsi Rudo], home["members"].map { it["first_name"] }
    assert_equal [ "id", "first_name", "keeper", "you", "status", "joined_on" ].sort, home["members"].first.keys.sort
    assert_equal 1, home["this_month"]["month"]
    assert_equal "Tsitsi", home.dig("this_month", "recipient", "first_name")
    assert_equal({ "Chipo" => "missing", "Tsitsi" => "waiting", "Rudo" => "missing" },
      home["this_month"]["members"].to_h { [ it.dig("member", "first_name"), it["state"] ] })
    assert_equal [ "Chipo cash", 0, 12_000 ], home["locations"].first.values_at("label", "balance_cents", "waiting_change_cents")
    assert_equal 12_000, home.dig("position", "owed_cents")
    assert_equal 12_000, home.dig("position", "owed_cleared_by_confirming_cents"), "M20 #4"
    assert_equal 1, home["waiting_for_you"]
    assert_nil home["disputed"], "only the keeper sees the disputed count"

    position = api(:get, g("/position"), as: "Rudo")["data"]
    assert_equal [ 3, "2027-01-05", 12_000 ], position.values_at("payout_month", "payout_due_on", "owed_cents")
    assert position["share_out_if_ended_today"].key?("share_of_charges_cents")

    rotation = api(:get, g("/rotation"))["data"]
    assert_equal [ [ 1, "Tsitsi", true ], [ 2, "Chipo", false ], [ 3, "Rudo", false ] ],
      rotation["months"].map { [ it["month"], it.dig("recipient", "first_name"), it["due"] ] }

    book = api(:get, g("/entries"))
    assert_equal [ "contribution" ], book["data"].map { it["kind"] }
    row = book["data"].first
    assert_equal [ "pending", "Tsitsi paid in for month 1", 1, 10_000, 2_000 ], row.values_at("status", "summary", "month", "round_cents", "savings_cents")
    assert_equal [ "Tsitsi" ], row["waiting_on"].map { it["first_name"] }
    assert_equal 1, book.dig("meta", "total")
    assert_equal [], api(:get, "#{g("/entries")}?status=confirmed")["data"]

    places = api(:get, g("/locations"))
    assert_equal [ "Chipo cash" ], places["data"].map { it["label"] }
    assert_equal 0, places.dig("meta", "pool_total_cents")
  end

  test "tenancy: a group I'm not in is a 404; consent is still required" do
    outsider = create_user("Nyasha")
    @tokens["Nyasha"] = Session.issue_token!(user: outsider, name: "agent").token
    api(:get, g, as: "Nyasha")
    assert_response :not_found
    assert_equal [], api(:get, "/groups", as: "Nyasha")["data"]
    api(:post, g("/entries"), as: "Nyasha", params: { kind: "payout", month: 1, location_id: @cash.id })
    assert_response :not_found

    Consent.where(user: @tsitsi).delete_all
    api(:get, "/groups", as: "Tsitsi")
    assert_response :forbidden
    assert_equal "consent_required", response.parsed_body.dig("error", "code")
  end

  test "the keeper records a contribution (idempotent), the member confirms it; others get keeper_only" do
    params = { kind: "contribution", member_id: mid(@rudo), month: 1, location_id: @cash.id }
    api(:post, g("/entries"), as: "Tsitsi", params: params, key: "k-0")
    assert_response :forbidden
    assert_equal "keeper_only", response.parsed_body.dig("error", "code")

    written = nil
    assert_difference("Mukando::Entry.count", 1) do
      written = api(:post, g("/entries"), params: params, key: "rudo-nov")
      assert_response :created
      api(:post, g("/entries"), params: params, key: "rudo-nov")
      assert_equal "true", response.headers["Idempotent-Replayed"]
    end
    entry = written.dig("data", "entry")
    assert_equal [ 12_000, 10_000, 2_000, "pending" ], entry.values_at("amount_cents", "round_cents", "savings_cents", "status"),
      "both parts omitted: what is still unrecorded for the month"
    assert_equal [ "Chipo cash", 12_000 ], written.dig("data", "locations", 0).values_at("label", "waiting_change_cents")

    # Recording it again is refused by the same service as on the web.
    again = api(:post, g("/entries"), params: params.merge(round_amount: "10"), key: "rudo-nov-2")
    assert_response :unprocessable_entity
    assert_equal "mukando_error", again.dig("error", "code")

    waiting = api(:get, "/confirmations", as: "Rudo")["data"]["waiting_for_you"]
    assert_equal [ "Rudo paid in for month 1" ], waiting.map { it.dig("entry", "summary") }
    api(:post, "/confirmations/#{waiting.first["id"]}/dispute", as: "Rudo", params: {})
    assert_response :bad_request, "a dispute needs a note"

    done = api(:post, "/confirmations/#{waiting.first["id"]}/confirm", as: "Rudo", params: {}, key: "c-1")
    assert_response :success
    assert_equal "confirmed", done.dig("data", "entry", "status")
    assert_equal [], api(:get, "/confirmations", as: "Rudo")["data"]["waiting_for_you"]
    api(:post, "/confirmations/#{waiting.first["id"]}/confirm", as: "Rudo", params: {})
    assert_response :not_found, "nothing left to answer"
    assert_equal 12_000, @group.book.pool_total_cents
  end

  test "a dispute reaches the keeper with its note; she reverses it (nothing edited in place)" do
    entry = contribute!(@group, @chipo, @tsitsi, 0, @cash)
    cid = api(:get, "/confirmations", as: "Tsitsi").dig("data", "waiting_for_you", 0, "id")
    api(:post, "/confirmations/#{cid}/dispute", as: "Tsitsi", params: { note: "I paid $100.00 only" })
    assert_response :success

    flagged = api(:get, "/confirmations")["data"]["disputed_in_groups_you_keep"]
    assert_equal [ "I paid $100.00 only" ], flagged.first.dig("entry", "confirmations").filter_map { it["note"] }
    assert_equal 1, api(:get, g)["data"]["disputed"]
    rudo_view = api(:get, g("/entries/#{entry.id}"), as: "Rudo")["data"]
    assert_nil rudo_view["confirmations"].first["note"], "a dispute note is for the keeper and its writer"

    reversed = api(:post, g("/entries/#{entry.id}/reverse"), params: { note: "Wrong amount" }, key: "rev-1")
    assert_response :success
    assert_equal [ "reversed", "reversal" ], [ reversed.dig("data", "reversed", "status"), reversed.dig("data", "reversal", "kind") ]
    assert entry.reload.reversed?
  end

  test "C-12 (c): an entry note goes to the keeper, its recorder and its confirmers; other members get null" do
    entry = contribute!(@group, @chipo, @tsitsi, 0, @cash, note: "Paid at the clinic gate")
    seen = %w[Chipo Tsitsi Rudo].to_h { [ it, api(:get, g("/entries/#{entry.id}"), as: it).dig("data", "note") ] }
    assert_equal({ "Chipo" => "Paid at the clinic gate", "Tsitsi" => "Paid at the clinic gate", "Rudo" => nil }, seen)
    assert_not api(:get, g("/entries"), as: "Rudo").to_json.include?("clinic gate"), "nor in the book"
  end

  test "F4 by API: a loan is checked (dry run), recorded with L-1 lines and Legal's P2 warning, confirmed, repaid" do
    pay = ->(u) { e = contribute!(@group, @chipo, u, 0, @cash); confirm!(e, u) if e.pending? }
    [ @chipo, @tsitsi, @rudo ].each(&pay)
    params = { kind: "loan", member_id: mid(@rudo), amount: "60", location_id: @cash.id }

    assert_no_difference([ "Mukando::Loan.count", "Mukando::Entry.count" ]) do
      check = api(:post, g("/entries"), params: params.merge(dry_run: true))
      assert_response :success
      loan = check.dig("data", "loan")
      assert_equal true, check.dig("data", "dry_run")
      assert_equal [ 6_000, 6_000, "10%", 600, 6_600, "2027-01-05", true ],
        loan.values_at("money_lent_cents", "amount_paid_to_borrower_cents", "interest_rate_flat", "charge_cents", "total_cents", "due_on", "high_annual_rate")
      assert_match(/\AThat's about \d+% a year: \$6\.00 on \$60\.00, repaid by 5 Jan 2027\. Zimbabwe's law limits interest on any loan/, loan["rate_warning"])
      assert loan["rate_warning"].end_with?("The charge is your group's own rule. Dura doesn't set or advise on rates.")
    end

    too_much = api(:post, g("/entries"), params: params.merge(amount: "100"))
    assert_response :unprocessable_entity
    assert_equal "The pool can lend $60.00 (savings and repayments only).", too_much.dig("error", "message")

    body = api(:post, g("/entries"), params: params, key: "loan-rudo")
    assert_response :created
    assert_equal [ "loan_out", "pending" ], body.dig("data", "entry").values_at("kind", "status")
    loan_id = body.dig("data", "loan", "id")
    assert_equal "pending", body.dig("data", "loan", "state")

    # C-1: the borrower's confirmation carries the lines and the warning.
    waiting = api(:get, "/confirmations", as: "Rudo").dig("data", "waiting_for_you", 0)
    assert_equal [ 6_000, 6_000, "10%" ], waiting["loan"].values_at("money_lent_cents", "amount_paid_to_borrower_cents", "interest_rate_flat")
    assert waiting.dig("loan", "rate_warning").present?
    api(:post, "/confirmations/#{waiting["id"]}/confirm", as: "Rudo", params: {})

    repaid = api(:post, g("/entries"), params: { kind: "repayment", loan_id: loan_id, amount: "30", location_id: @cash.id })
    assert_response :created
    assert_equal "Rudo repaid her loan", repaid.dig("data", "entry", "summary")
    loans = api(:get, g("/loans"), as: "Tsitsi")["data"]
    assert_equal [ [ "open", 6_600, 3_000 ] ], loans.map { it.values_at("state", "left_to_repay_cents", "repayments_waiting_cents") }
    one = api(:get, g("/loans/#{loan_id}"))["data"]
    assert_equal %w[loan_out loan_repayment], one["entries"].map { it["kind"] }
  end

  test "places: C-8 labels refused with Legal's words; the keeper adds and puts away a place" do
    bad = api(:post, g("/locations"), params: { holder_member_id: mid(@rudo), kind: "account", label: "Rudo 0772 123 456" })
    assert_response :unprocessable_entity
    assert_includes bad.dig("error", "message"), "Don't enter full account, card or phone numbers."

    api(:post, g("/locations"), as: "Rudo", params: { holder_member_id: mid(@rudo), kind: "cash", label: "Rudo cash" })
    assert_response :forbidden

    made = api(:post, g("/locations"), params: { holder_member_id: mid(@rudo), kind: "account", label: "Rudo — CBZ …1234" }, key: "loc-1")
    assert_response :created
    assert_equal [ "Rudo — CBZ …1234", "account", "Rudo" ], [ made.dig("data", "label"), made.dig("data", "kind"), made.dig("data", "holder", "first_name") ]
    put_away = api(:post, g("/locations/#{made.dig("data", "id")}/archive"), params: {})
    assert_response :success
    assert_equal true, put_away.dig("data", "archived")
  end

  test "swaps and the keeper handover: asked by one member, answered by the other" do
    asked = api(:post, g("/swaps"), as: "Rudo", params: { with_member_id: mid(@chipo) })
    assert_response :created
    swap_id = asked.dig("data", "id")
    assert_equal [ swap_id ], api(:get, g("/rotation"))["data"]["swaps_waiting"].map { it["id"] }

    api(:post, g("/swaps/#{swap_id}/accept"), as: "Rudo", params: {})
    assert_response :unprocessable_entity, "the asker can't accept her own request"
    api(:post, g("/swaps/#{swap_id}/accept"), as: "Chipo", params: {}, key: "swap-yes")
    assert_response :success
    assert_equal({ "Rudo" => 2, "Chipo" => 3 }, @cycle.reload.turns.includes(:member).to_h { [ it.member.display_name, it.month_index + 1 ] }.slice("Rudo", "Chipo"))

    api(:post, g("/keeper"), as: "Tsitsi", params: { member_id: mid(@tsitsi) })
    assert_response :unprocessable_entity
    offered = api(:post, g("/keeper"), params: { member_id: mid(@tsitsi) })
    assert_response :created
    assert_equal [ "Chipo", "Tsitsi" ], [ offered.dig("data", "keeper", "first_name"), offered.dig("data", "keeper_offer", "first_name") ]
    taken = api(:post, g("/keeper/accept"), as: "Tsitsi", params: {})
    assert_equal [ "Tsitsi", nil, true ], [ taken.dig("data", "keeper", "first_name"), taken.dig("data", "keeper_offer"), taken.dig("data", "you", "keeper") ]
  end

  test "F5 by API: the share-out lines, a loan write-off the other members agree to, finalise, receipts" do
    pay_month = lambda do |i|
      [ @chipo, @tsitsi, @rudo ].each { |u| e = contribute!(@group, @chipo, u, i, @cash); confirm!(e, u) if e.pending? }
    end
    pay_month.(0)
    loan = Mukando::RecordLoan.call(group: @group, user: @chipo, member_id: mid(@rudo), principal_cents: 6_000, location_id: @cash.id)
    confirm!(loan.disbursement, @rudo)
    confirm!(Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 0, location_id: @cash.id), @tsitsi)

    early = api(:get, g("/share_out"))["data"]
    assert_equal [ false, false, false ], [ early["final"], early["ready"], early.dig("you_can", "finalise") ]
    api(:post, g("/share_out/finalise"), params: {})
    assert_response :unprocessable_entity
    assert_equal "The share-out can be finalised from 5 Jan 2027.", response.parsed_body.dig("error", "message")

    travel_to Time.zone.local(2026, 12, 5, 12)
    pay_month.(1)
    Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 1, location_id: @cash.id)
    travel_to Time.zone.local(2027, 1, 5, 12)
    pay_month.(2)
    payout = api(:post, g("/entries"), params: { kind: "payout", month: 3, location_id: @cash.id })
    assert_response :created
    assert_equal 30_000, payout.dig("data", "entry", "amount_cents"), "amount omitted: the pot left"
    confirm!(@group.entries.find(payout.dig("data", "entry", "id")), @rudo)

    lines = api(:get, g("/share_out"))["data"]["lines"].index_by { it.dig("member", "first_name") }
    assert_equal [ -400, 400, 6_600 ], lines["Rudo"].values_at("net_cents", "still_owes_cents", "loans_owed_cents")
    assert_equal 6_200, lines["Chipo"]["net_cents"]
    refused = api(:post, g("/share_out/finalise"), params: {})
    assert_equal "Rudo still owes $4.00. Record what she pays, or a write-off the group agrees to, first.", refused.dig("error", "message")

    off = api(:post, g("/entries"), params: { kind: "write_off", member_id: mid(@rudo), note: "Agreed at our meeting" })
    assert_response :created
    assert_equal [ "write_off", 400 ], off.dig("data", "entry").values_at("kind", "amount_cents")
    assert_equal [ "Tsitsi" ], off.dig("data", "entry", "waiting_on").map { it["first_name"] }, "a loan the pool lost comes off both other lines; the keeper's own is implicit"
    cid = api(:get, "/confirmations", as: "Tsitsi").dig("data", "waiting_for_you", 0, "id")
    api(:post, "/confirmations/#{cid}/confirm", as: "Tsitsi", params: {})

    ready = api(:get, g("/share_out"))["data"]
    assert_equal true, ready.dig("you_can", "finalise")
    final = api(:post, g("/share_out/finalise"), params: {}, key: "finalise-1")
    assert_response :success
    assert_equal true, final.dig("data", "final")
    assert_equal final.dig("data", "lines").sum { it["net_cents"] }, final.dig("data", "payments").sum { it["amount_cents"] }
    assert @cycle.reload.closed?
    receipt = api(:get, "/confirmations", as: "Tsitsi").dig("data", "waiting_for_you").map { it.dig("entry", "kind") }
    assert_equal [ "share_out" ], receipt.uniq
  end

  test "M1: a person in a savings group only (no household) uses the API" do
    assert_empty @rudo.memberships, "Rudo is only in the savings group"
    api(:get, g, as: "Rudo")
    assert_response :success
    assert_equal 3, response.parsed_body.dig("data", "position", "payout_month")
  end
end
