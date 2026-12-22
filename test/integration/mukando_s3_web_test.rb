require "test_helper"

# Mukando on the web, slice S3 (tmp/BRIEF.md M6, M7, M8, M10, M12, M19, M20;
# Legal C-1, C-6, C-8, C-11, rulings 5.7/5.8): pool loans with the L-1 lines
# and the P2 warning, repayments, handovers both custodians confirm, places
# and archiving, turn swaps, reverse and record again, the share-out with
# its write-off, keeper handover, leaving and the CSV export.
class MukandoS3WebTest < ActionDispatch::IntegrationTest
  FOOTER = "Dura only keeps your group's records. Your money stays with your members: Dura never holds or moves it."
  P2_TAIL = "Zimbabwe's law limits interest on any loan, including in a savings group, to 5% a year at present. " \
    "Interest above that can't be enforced, and the borrower can claim back what was paid above it for two years. " \
    "The charge is your group's own rule. Dura doesn't set or advise on rates."

  setup do
    travel_to Time.zone.local(2026, 11, 10, 12)
    @group, @u = mukando_group!(%w[Chipo Tsitsi Rudo])
    @chipo, @tsitsi, @rudo = @u.values_at("Chipo", "Tsitsi", "Rudo")
    # Tsitsi month 1 (5 Nov), Chipo month 2, Rudo month 3 (5 Jan 2027).
    @cycle = start_cycle!(@group, @chipo, order: [ @tsitsi, @chipo, @rudo ].map { mem(@group, it).id })
    @cash = location!(@group, @chipo, @chipo, "Chipo cash")
    @ecocash = location!(@group, @chipo, @tsitsi, "Tsitsi — EcoCash", kind: "account")
  end

  teardown { travel_back }

  def assert_footer = assert_select("#mukando-footer", text: /#{Regexp.escape(FOOTER)}/)

  def pay_month!(index, location = @cash)
    [ @chipo, @tsitsi, @rudo ].each do |u|
      entry = contribute!(@group, @chipo, u, index, location)
      confirm!(entry, u) if entry.pending?
    end
  end

  def p2(principal, charge, due)
    /That's about \d+% a year: #{Regexp.escape(charge)} on #{Regexp.escape(principal)}, repaid by #{Regexp.escape(due)}\. #{Regexp.escape(P2_TAIL)}/
  end

  test "F4 on the web: a loan is checked (L-1 lines + P2 warning), recorded, confirmed by the borrower, repaid" do
    pay_month!(0)
    sign_in_as @chipo
    get mukando_group_record_path(@group)
    assert_select ".mk-choice", text: /A loan from the pool/
    get mukando_group_record_path(@group, kind: "loan")
    assert_select "#mk-lendable", text: /The pool can lend \$60\.00/
    assert_select "#record_amount[value]", count: 0 # L-5: nothing pre-filled
    assert_footer

    params = { kind: "loan", record: { member_id: mem(@group, @rudo).id, amount: "100", location_id: @cash.id } }
    assert_no_difference("Mukando::Loan.count") { post mukando_group_record_path(@group), params: params }
    assert_response :unprocessable_entity
    assert_select ".err", text: "The pool can lend $60.00 (savings and repayments only)."

    params[:record][:amount] = "60"
    assert_no_difference([ "Mukando::Loan.count", "Mukando::Entry.count" ]) { post mukando_group_record_path(@group), params: params }
    assert_response :success
    assert_select "#mk-loan-check", text: "Check the loan to Rudo"
    assert_select ".disclosure .kv", text: /Money lent\s*\$60\.00/
    assert_select ".disclosure .kv", text: /Amount paid to borrower\s*\$60\.00/
    assert_select ".disclosure .kv", text: /Interest rate \(flat\)/
    assert_select ".mk-loan-warn[role=note]", text: p2("$60.00", "$6.00", "5 Jan 2027")
    # M21 #6: the charge sits directly under the L-1 trio, then "Lent on".
    assert_equal [ "Money lent", "Amount paid to borrower", "Interest rate (flat)", "Charge (the group's rule)", "Lent on" ],
      css_select(".disclosure .kv span").map { it.text.strip }
    assert_select ".disclosure .kv", text: /Lent on\s*10 Nov 2026/

    params[:record][:checked] = "1"
    assert_difference("Mukando::Loan.count", 1) { post mukando_group_record_path(@group), params: params }
    loan = Mukando::Loan.last
    assert_redirected_to mukando_group_loan_path(@group, loan)
    follow_redirect!
    assert_select "body", text: /Recorded the \$60\.00 loan to Rudo\. It counts once Rudo confirms it\./
    assert_select ".mk-pill", text: "Waiting for Rudo to confirm"
    assert_select ".mk-loan-warn", text: p2("$60.00", "$6.00", "5 Jan 2027")
    assert_equal [ "Money lent", "Amount paid to borrower", "Interest rate (flat)", "Charge (the group's rule)", "Lent on" ],
      css_select("#mk-loan-terms .disclosure .kv span").map { it.text.strip }
    assert_footer

    # C-1: the borrower's confirmation carries the lines and the warning.
    sign_in_as @rudo
    get mukando_confirmations_path
    assert_select ".mk-confirm", text: /Loan to Rudo/ do
      assert_select ".disclosure .kv", text: /Money lent\s*\$60\.00/
      assert_select ".mk-loan-warn", text: p2("$60.00", "$6.00", "5 Jan 2027")
    end
    patch mukando_confirmation_path(Mukando::Notices.waiting_for(@rudo).first), params: { decision: "confirm" }
    assert loan.reload.open?

    sign_in_as @chipo
    get mukando_group_path(@group)
    assert_select "#mk-loans .mk-row-link", text: /Rudo · \$60\.00.*\$66\.00 left to repay by 5 Jan 2027/m
    assert_select "#mk-loans", text: /demand/i, count: 0 # C-11
    post mukando_group_record_path(@group), params: { kind: "repayment", record: { loan_id: loan.id, amount: "70", location_id: @ecocash.id } }
    assert_select ".err", text: "Rudo has $66.00 left to repay."
    post mukando_group_record_path(@group), params: { kind: "repayment", record: { loan_id: loan.id, amount: "30", location_id: @ecocash.id } }
    follow_redirect!
    assert_select "body", text: /Recorded \$30\.00 repaid by Rudo\. It counts once Rudo confirms it\./
    get mukando_group_loan_path(@group, loan)
    assert_select "#mk-loan-balance .kv", text: /Waiting for confirmation\s*\$30\.00/
    assert_select "#mk-loan-balance .kv.total", text: /Left\s*\$66\.00/
  end

  test "a 0% loan has the L-1 lines and no warning" do
    # No entries yet: start the cycle again, with no charge.
    Mukando::Turn.where(cycle_id: @cycle.id).delete_all
    Mukando::Cycle.where(id: @cycle.id).delete_all
    start_cycle!(@group, @chipo, charge_bps: 0)
    pay_month!(0)
    sign_in_as @chipo
    post mukando_group_record_path(@group), params: { kind: "loan", record: { member_id: mem(@group, @rudo).id, amount: "20", location_id: @cash.id } }
    assert_select ".disclosure .kv", text: /Interest rate \(flat\)\s*0% \(no interest\)/
    assert_select ".mk-loan-warn", count: 0
  end

  test "F4 handover: both custodians confirm; neither place changes before; places can be put away" do
    pay_month!(0)
    sign_in_as @chipo
    post mukando_group_record_path(@group), params: { kind: "handover",
      record: { from_location_id: @cash.id, to_location_id: @ecocash.id, amount: "200" } }
    follow_redirect!
    assert_select "body", text: /Recorded the \$200\.00 handover from Chipo cash to Tsitsi — EcoCash\. Both places change once Tsitsi confirms\./
    get mukando_group_locations_path(@group)
    assert_select "##{ActionView::RecordIdentifier.dom_id(@cash)} .kv", text: /\$360\.00\s*−\$200\.00 waiting/
    assert_select "##{ActionView::RecordIdentifier.dom_id(@ecocash)} .kv", text: /\$0\.00\s*\+\$200\.00 waiting/
    assert_select ".kv.total", text: /\$360\.00/
    assert_footer

    sign_in_as @tsitsi
    get mukando_group_path(@group)
    assert_select "#mk-waiting .mk-confirm", text: /Handover from Chipo cash to Tsitsi — EcoCash/
    patch mukando_confirmation_path(Mukando::Notices.waiting_for(@tsitsi).first), params: { decision: "confirm" }
    assert_equal [ 16_000, 20_000 ], [ @group.book.balance_cents(@cash), @group.book.balance_cents(@ecocash) ]

    # C-8: the label rule's own words; an emptied place can be put away.
    sign_in_as @chipo
    post mukando_group_record_path(@group), params: { kind: "location", record: { holder_member_id: mem(@group, @rudo).id, location_kind: "account", label: "Rudo 0772 123 456" } }
    assert_select ".err", text: /Use a short label, like 'Rudo — EcoCash' or 'Chipo — CBZ …1234'\. Don't enter full account, card or phone numbers\./
    spare = location!(@group, @chipo, @rudo, "Rudo — CBZ …1234", kind: "account")
    get mukando_group_locations_path(@group)
    assert_select "##{ActionView::RecordIdentifier.dom_id(spare)} button", text: "Put away"
    assert_select "##{ActionView::RecordIdentifier.dom_id(@cash)} button", count: 0
    post archive_mukando_group_location_path(@group, spare)
    assert spare.reload.archived_at
    post archive_mukando_group_location_path(@group, @cash)
    follow_redirect!
    assert_select "body", text: /Hand over what Chipo cash holds first\./
  end

  test "M6: a turn swap waits for the other member; she accepts on her group home" do
    sign_in_as @rudo
    get mukando_group_rotation_path(@group)
    assert_select "#mk-month-0 .kv", text: /Month 1 \(5 Nov 2026\)\s*Tsitsi/
    assert_select "#mk-month-2 .kv", text: /Rudo \(you\)/
    assert_footer
    post mukando_group_swaps_path(@group), params: { with_member_id: mem(@group, @chipo).id }
    follow_redirect!
    assert_select "body", text: /Asked Chipo to swap months\. Nothing changes until she agrees\./
    assert_equal mem(@group, @rudo).id, @cycle.reload.recipient(2).id

    sign_in_as @chipo
    get mukando_group_path(@group)
    assert_select "#mk-waiting .mk-swap", text: /Rudo asks to swap payout months with you/
    assert_select "#mk-waiting .mk-swap", text: /You'd get the pot in Month 3 \(5 Jan 2027\) instead of Month 2 \(5 Dec 2026\)/
    swap = @cycle.swaps.last
    patch mukando_group_swap_path(@group, swap), params: { answer: "accepted" }
    assert_equal [ mem(@group, @rudo).id, mem(@group, @chipo).id ], [ @cycle.reload.recipient(1).id, @cycle.recipient(2).id ]

    # A month already paid out can't move.
    pay_month!(0)
    confirm!(Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 0, location_id: @cash.id), @tsitsi)
    sign_in_as @tsitsi
    post mukando_group_swaps_path(@group), params: { with_member_id: mem(@group, @rudo).id }
    follow_redirect!
    assert_select "body", text: /Tsitsi's month has already been paid out\./
  end

  test "R24: a disputed entry is reversed and the Record sheet opens filled in to record it again" do
    entry = contribute!(@group, @chipo, @rudo, 0, @cash)
    dispute!(entry, @rudo, note: "I paid $100.00 only")
    sign_in_as @chipo
    get mukando_group_path(@group)
    assert_select "#mk-flagged .mk-said", text: /Rudo said: “I paid \$100\.00 only”/
    # M20 #2: disputed is not waiting.
    assert_select "#mk-this-month li", text: /Rudo\s*\$120\.00 disputed/
    assert_select "#mk-pool .kv", text: /\$0\.00\s*\+\$120\.00 disputed/
    post reverse_mukando_group_entry_path(@group, entry), params: { note: "Wrong amount" }
    assert_response :see_other
    assert_match %r{/record\?kind=contribution}, response.location
    follow_redirect!
    assert_select "#record_member_id option[selected]", text: "Rudo"
    assert_select "#record_round_amount[value=?]", "100"
    assert_select "#mk-explain", text: /Rudo will be asked to confirm it\./
    assert_select "label[for=record_occurred_on]", text: "When was it paid?"
    assert_select "#record_occurred_on[lang=en-GB]"
    assert_select ".mk-date-echo", text: "10 Nov 2026"
    assert_select ".back", text: "Record something else"
    assert entry.reload.reversed?
  end

  test "M20: the rules card lists the rules; I owe notes what confirming clears; book badges sit on their own row" do
    travel_to Time.zone.local(2026, 12, 6, 12)
    contribute!(@group, @chipo, @tsitsi, 1, @cash)
    sign_in_as @tsitsi
    get mukando_group_path(@group)
    assert_select "#mk-rules li", text: "Loans from the pool: 10% of the amount borrowed, charged once, repaid by the end of the cycle."
    assert_select "#mk-rules li", minimum: 4
    assert_select "#mk-position .kv", text: /I owe\s*\$240\.00/
    assert_select "#mk-owe-clearing", text: "Confirming the waiting payment clears $120.00 of this."
    assert_select "#mk-book .mk-entry .mk-entry-sub .mk-pill", text: "Waiting for confirmation"
    assert_select "#mk-share-today summary", text: /Share-out if the cycle ended today/
    assert_select "#mk-share-today .mk-breakdown .kv", text: /Savings paid in/
  end

  test "F5 on the web: the share-out preview, a negative line's two ways out, a write-off the group agrees to, finalise, receipts" do
    pay_month!(0)
    loan = Mukando::RecordLoan.call(group: @group, user: @chipo, member_id: mem(@group, @rudo).id, principal_cents: 6_000, location_id: @cash.id)
    confirm!(loan.disbursement, @rudo)
    confirm!(Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 0, location_id: @cash.id), @tsitsi)
    sign_in_as @chipo
    get mukando_group_share_out_path(@group)
    assert_select "#mk-share-early", text: /if the cycle ended today/
    assert_select "#mk-finalise button[disabled]", text: "Finalise the share-out"
    assert_footer

    travel_to Time.zone.local(2026, 12, 5, 12)
    pay_month!(1)
    assert Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 1, location_id: @cash.id).confirmed?, "her own payout"
    travel_to Time.zone.local(2027, 1, 5, 12)
    pay_month!(2)
    confirm!(Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 2, location_id: @cash.id), @rudo)

    get mukando_group_share_out_path(@group)
    assert_select "#mk-line-#{mem(@group, @chipo).id} summary b", text: "$62.00"
    assert_select "#mk-line-#{mem(@group, @rudo).id} summary b", text: "Still owes $4.00"
    assert_select "#mk-line-#{mem(@group, @rudo).id} .mk-breakdown .kv", text: /Left on her loan\s*−\$66\.00/
    assert_select "#mk-owing h2", text: "Rudo still owes $4.00"
    assert_select "#mk-owing .mk-ways li", text: /She pays it\./
    assert_select "#mk-way-pay", text: /records what she pays \(a loan repayment\) and she confirms it/
    assert_select "#mk-owing .mk-ways li", text: /The group lets it go\..*a loan the pool can't get back comes off everyone else's.*she isn't asked/m
    # M21 #2: no net "Share-out total"; what is payable, what the pool holds, and the gap.
    assert_select "#mk-share-totals", text: /Share-out total/, count: 0
    assert_select "#mk-share-totals .kv", text: /Payable to members\s*\$124\.00/
    assert_select "#mk-share-totals .kv", text: /The pool holds\s*\$120\.00/
    assert_select "#mk-short", text: /Short by \$4\.00: what Rudo still owes/
    assert_select "#mk-rounding", text: /Cents are rounded so the lines add up exactly/
    assert_select "#mk-round-explained", text: "The round: the part of each payment that goes to that month's recipient."
    assert_select ".hint", text: /plus any money still owed to her/
    # M21: before anyone agrees, every line before and after.
    assert_select "#mk-write-off-preview-#{mem(@group, @rudo).id} #mk-effect-#{mem(@group, @chipo).id}", text: /\$62\.00 → \$60\.00/
    assert_select "#mk-write-off-preview-#{mem(@group, @rudo).id} #mk-effect-#{mem(@group, @rudo).id}", text: /owes \$4\.00 → \$0\.00/
    assert_select "#mk-finalise .mk-blockers li", text: "Someone still owes (see above)."
    post mukando_group_share_out_path(@group)
    follow_redirect!
    assert_select "body", text: /Rudo still owes \$4\.00\. Record what she pays, or a write-off the group agrees to, first\./

    post write_off_mukando_group_share_out_path(@group), params: { member_id: mem(@group, @rudo).id, note: "Agreed at our meeting" }
    follow_redirect!
    assert_select "body", text: /Recorded the write-off of \$4\.00 for Rudo\. It counts once Tsitsi agrees\./
    assert_select "#mk-write-offs-waiting", text: /\$4\.00 for Rudo: Waiting for Tsitsi/

    sign_in_as @rudo
    assert_empty Mukando::Notices.waiting_for(@rudo), "she isn't asked about her own debt"
    sign_in_as @tsitsi
    get mukando_group_path(@group)
    assert_select "#mk-waiting .mk-write-off-explain", text: /Yours would go from \$62\.00 to \$60\.00\./
    # Nick after 3b: the heading, only the rule that applies to her, and what a no means.
    assert_select "#mk-waiting .mk-what b", "Write-off of what Rudo still owes"
    assert_select "#mk-waiting .mk-write-off-explain", text: /This was a loan from the pool, so it comes off everyone else's share in proportion\./
    assert_select "#mk-waiting .mk-write-off-explain", text: /round money she owes you/, count: 0
    assert_select "#mk-waiting .mk-write-off-no", "If anyone says no, Rudo still owes $4.00 and nothing changes."
    assert_select "#mk-waiting .mk-effect .kv", text: /Chipo\s*\$62\.00 → \$60\.00/
    assert_select "#mk-waiting .mk-effect .kv", text: /Tsitsi \(you\)\s*\$62\.00 → \$60\.00/
    assert_select "#mk-waiting button", text: "I agree"
    patch mukando_confirmation_path(Mukando::Notices.waiting_for(@tsitsi).first), params: { decision: "confirm" }

    sign_in_as @chipo
    get mukando_group_share_out_path(@group)
    assert_select "#mk-line-#{mem(@group, @rudo).id} summary b", text: "$0.00"
    assert_select "#mk-line-#{mem(@group, @rudo).id} .mk-breakdown .kv", text: /Written off by Tsitsi and Chipo\s*\+\$4\.00/
    assert_select "#mk-line-#{mem(@group, @tsitsi).id} .mk-breakdown .kv", text: /Share of a write-off\s*−\$2\.00/
    assert_select "#mk-share-totals .mk-written-off", text: "$4.00 written off for Rudo, agreed by Tsitsi and Chipo."
    assert_select "#mk-line-#{mem(@group, @rudo).id} .mk-written-off", text: "$4.00 written off, agreed by Tsitsi and Chipo."
    assert_select "#mk-short", count: 0
    # M21 #3: open by default on the ready screen, with the payment plan finalising will record.
    assert_select "details.mk-share-line[open]", count: 3
    assert_select "#mk-plan-#{mem(@group, @tsitsi).id} .kv", text: /Chipo cash → Tsitsi\s*\$60\.00/
    assert_select "#mk-plan-#{mem(@group, @rudo).id}", count: 0
    assert_select "#mk-finalise button:not([disabled])", text: "Finalise the share-out"
    post mukando_group_share_out_path(@group)
    follow_redirect!
    assert_select "body", text: /The share-out is final and the cycle has closed\./
    assert_select "#mk-line-#{mem(@group, @tsitsi).id} .mk-pill", text: "Waiting for confirmation"
    assert @cycle.reload.closed?

    sign_in_as @tsitsi
    get mukando_confirmations_path
    assert_select ".mk-confirm", text: /Share-out to Tsitsi.*Your share-out from the cycle/m
    patch mukando_confirmation_path(Mukando::Notices.waiting_for(@tsitsi).first), params: { decision: "confirm" }
    get mukando_group_share_out_path(@group)
    assert_select "#mk-line-#{mem(@group, @tsitsi).id} .mk-pill", text: "Received"
  end

  test "M21 on the web: Rudo's unpaid round money to Chipo; option 1 names it, only Chipo bears the write-off" do
    pay_month!(0)
    confirm!(Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 0, location_id: @cash.id), @tsitsi)
    travel_to Time.zone.local(2026, 12, 5, 12)
    [ @chipo, @tsitsi ].each { |u| contribute!(@group, @chipo, u, 1, @cash).then { confirm!(it, u) if it.pending? } }
    confirm!(contribute!(@group, @chipo, @rudo, 1, @cash, round_cents: 0, savings_cents: 2_000), @rudo) # misses Chipo's round
    Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 1, location_id: @cash.id)
    travel_to Time.zone.local(2027, 1, 5, 12)
    pay_month!(2)
    confirm!(Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 2, location_id: @cash.id), @rudo)

    sign_in_as @chipo
    get mukando_group_share_out_path(@group)
    assert_select "#mk-line-#{mem(@group, @rudo).id} summary b", text: "Still owes $40.00"
    assert_select "#mk-way-pay", text: /records what she pays \(a late round payment to Chipo for month 2\) and she confirms it/
    assert_select "#mk-short", text: /Short by \$40\.00: what Rudo still owes/
    assert_select "#mk-write-off-preview-#{mem(@group, @rudo).id} #mk-effect-#{mem(@group, @tsitsi).id}", text: /no change/
    assert_select "#mk-write-off-preview-#{mem(@group, @rudo).id} #mk-effect-#{mem(@group, @chipo).id}", text: /\$160\.00 → \$120\.00/

    post write_off_mukando_group_share_out_path(@group), params: { member_id: mem(@group, @rudo).id }
    follow_redirect!
    assert_select "body", text: /Recorded the write-off of \$40\.00 for Rudo\. Only you bear it, so it counts now\./
    assert_empty Mukando::Notices.waiting_for(@tsitsi), "Tsitsi bears nothing, so she isn't asked"
    assert_select "#mk-line-#{mem(@group, @rudo).id} .mk-written-off", text: "$40.00 written off, agreed by Chipo."
    assert_select "#mk-line-#{mem(@group, @chipo).id} summary b", text: "$120.00"
    assert_select "#mk-line-#{mem(@group, @tsitsi).id} summary b", text: "$60.00"
  end

  test "M12: the keeper hands the book over; the new keeper accepts" do
    sign_in_as @chipo
    get mukando_group_keeper_path(@group)
    assert_select "h1", text: "Hand over the book"
    assert_footer
    post mukando_group_keeper_path(@group), params: { member_id: mem(@group, @tsitsi).id }
    follow_redirect!
    assert_select "#mk-offer-waiting", text: /Waiting for Tsitsi to accept/
    assert @group.reload.keeper?(@chipo)

    sign_in_as @tsitsi
    get mukando_group_path(@group)
    assert_select "#mk-keeper-offer", text: /Chipo asks you to keep the book/
    patch mukando_group_keeper_path(@group), params: { accept: "1" }
    follow_redirect!
    assert_select "body", text: /You keep the book for Sisters circle now\./
    assert @group.reload.keeper?(@tsitsi)
    assert_select "#mk-record"
  end

  test "leaving waits for the cycle; the CSV export and the agreement copy are there any time; others' groups 404" do
    contribute!(@group, @chipo, @rudo, 0, @cash)
    sign_in_as @rudo
    get mukando_group_membership_path(@group)
    assert_select "#mk-leave-later", text: /You can leave once this cycle has closed \(5 Jan 2027\)/
    assert_select "#mk-withdraw", text: /\AYou can withdraw this agreement at any time, free, by writing to privacy@muchiround.com/
    assert_footer
    delete mukando_group_membership_path(@group)
    follow_redirect!
    assert_select "body", text: /You can leave once this cycle has closed\./
    assert mem(@group, @rudo).active?

    get export_mukando_group_membership_path(@group, format: :csv)
    assert_equal "text/csv", response.media_type
    assert_match(/attachment; filename="dura-mukando-sisters-circle-2026-11-10\.csv"/, response.headers["Content-Disposition"])
    assert_match "Rudo paid in for month 1", response.body
    assert_no_match(/@example/, response.body, "no emails in the export")

    get agreement_mukando_group_membership_path(@group)
    assert_select "h1", text: "Join Sisters circle"
    assert_select ".hint", text: /version #{Mukando::GROUP_CONSENT_VERSION}/

    outsider = create_user("Nyasha")
    sign_in_as outsider
    [ mukando_group_share_out_path(@group), mukando_group_loans_path(@group), mukando_group_locations_path(@group),
      mukando_group_rotation_path(@group), mukando_group_keeper_path(@group), mukando_group_membership_path(@group),
      export_mukando_group_membership_path(@group, format: :csv) ].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "a member who isn't the keeper can't record, write off or finalise" do
    sign_in_as @tsitsi
    get mukando_group_record_path(@group)
    assert_response :not_found
    post write_off_mukando_group_share_out_path(@group), params: { member_id: mem(@group, @rudo).id }
    assert_response :not_found
    post mukando_group_share_out_path(@group)
    assert_response :not_found
    post archive_mukando_group_location_path(@group, @cash)
    assert_response :not_found
  end
end
