require "test_helper"

# Household loans from the piggy, Phase 1 (tmp/BRIEF.md): requests and
# approval, payout, repayment, skip/reschedule, forgiveness, closing, undo,
# privacy and the books staying honest.
class LoansTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 10, 28, 12)
    @household = create_household(name: "Moyo family", goal_cents: 300_000)
    @rudo = owner_of(@household)
    @tendai = create_user("Tendai")
    @household.memberships.create!(user: @tendai, role: "member")
    @piggy = @household.piggy
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
    cash_in!(@household, { @piggy => 250_000, @groceries => 20_000, @transport => 10_000 })
  end

  teardown { travel_back }

  def request!(principal = 200_000, user: @tendai, kind: :personal, months: 12, rate: "10", **opts)
    Loans::Request.call(household: @household, user: user, kind: kind, principal_cents: principal, months: months,
      rate_bps: Loan.parse_rate(rate), purpose: "Phone", **opts)
  end

  def personal_loan!(principal = 200_000, **opts)
    loan = request!(principal, **opts)
    Loans::Approve.call(loan: loan, user: @rudo)
    loan.reload
  end

  def joint_loan!(principal = 8_000, months: 2, into: @groceries)
    loan = request!(principal, user: @rudo, kind: :joint, months: months, rate: "0", destination_envelope_id: into.id)
    Loans::Approve.call(loan: loan, user: @tendai)
    loan.reload
  end

  def pocket = @tendai.reload.pocket
  def pocket_spending = env(pocket, "Spending")

  def repay!(loan, amount, user: @tendai, **opts)
    Loans::Repay.call(loan: loan, user: user, amount_cents: amount, **opts)
  end

  # --- Requests and approval (D2, R33-R36, AE2, AE8) ------------------------------

  test "a request moves nothing until another member approves it" do
    loan = request!
    assert loan.pending?
    assert_equal 250_000, @piggy.reload.balance_cents
    assert_equal 0, Ledger::Snapshot.new(@household).lent_out_cents
    assert_nil @tendai.reload.pocket
    assert_equal 22_000 * 10, loan.total_cents
    assert_equal [ 18_333 ] * 11 + [ 18_337 ], loan.instalments.map(&:amount_cents)
    assert_equal Date.new(2026, 11, 1), loan.start_on, "the default start is the next month start"
    assert_equal %w[requested], loan.events.map(&:kind)
    assert_equal @tendai, loan.borrower
  end

  test "AE8: approving pays out; declining moves nothing; a shrunken piggy refuses the approval" do
    declined = request!
    Loans::Decline.call(loan: declined, user: @rudo, note: "Not this month")
    assert_equal "declined", declined.reload.status
    assert_equal @rudo, declined.decided_by
    assert_equal 250_000, @piggy.reload.balance_cents

    loan = request!
    Ledger::MoveCash.call(household: @household, user: @rudo, from_id: @piggy.id, to_id: @groceries.id, amount_cents: 100_000)
    error = assert_raises(Ledger::Error) { Loans::Approve.call(loan: loan, user: @rudo) }
    assert_equal "The piggy has $1,500.00 in cash now, not enough for this $2,000.00 loan. Nothing moved.", error.message
    assert loan.reload.pending?
    assert_equal 150_000, @piggy.reload.balance_cents
    assert_nil @tendai.reload.pocket
  end

  test "AE2: a request above the piggy's cash is refused with the amount available" do
    Ledger::MoveCash.call(household: @household, user: @rudo, from_id: @piggy.id, to_id: @groceries.id, amount_cents: 170_000)
    error = assert_raises(Ledger::Error) { request!(100_000) }
    assert_equal "The piggy has $800.00 in cash. You can borrow up to $800.00.", error.message
    assert_empty @household.loans
  end

  test "the requester can't approve their own request; a non-member can't either" do
    loan = request!
    error = assert_raises(Ledger::Error) { Loans::Approve.call(loan: loan, user: @tendai) }
    assert_match "another member approves it", error.message
    assert_raises(Ledger::Error) { Loans::Approve.call(loan: loan, user: create_user("Chipo")) }
    assert loan.reload.pending?
  end

  test "the requester can cancel while pending, and only they can; nothing then can be approved" do
    loan = request!
    assert_raises(Ledger::Error) { Loans::Cancel.call(loan: loan, user: @rudo) }
    Loans::Cancel.call(loan: loan, user: @tendai)
    assert_equal "cancelled", loan.reload.status
    error = assert_raises(Ledger::Error) { Loans::Approve.call(loan: loan, user: @rudo) }
    assert_equal "This request has already been cancelled.", error.message
    assert_equal %w[requested cancelled], loan.events.map(&:kind)
  end

  test "R36: in a one-member household the request is paid out at once" do
    solo = create_household(name: "Banda house")
    owner = owner_of(solo)
    cash_in!(solo, { solo.piggy => 5_000 })
    loan = Loans::Request.call(household: solo, user: owner, kind: :joint, principal_cents: 3_000, months: 3,
      destination_envelope_id: env(solo, "Groceries").id)
    assert loan.open?
    assert_equal 2_000, solo.piggy.reload.balance_cents
    assert_equal %w[requested approved disbursed], loan.events.map(&:kind)
    assert loan.events.find_by(kind: "approved").details["auto"]
  end

  test "N5: limits on amount, rate and term; never from a pocket or the sample household" do
    assert_raises(Ledger::Error) { request!(0) }
    assert_raises(Ledger::Error) { request!(1_000, months: 0) }
    assert_raises(Ledger::Error) { request!(1_000, months: 61) }
    assert_raises(Ledger::Error) { request!(1_000, rate: "100.01") }
    assert_equal 2_000, request!(1_000, rate: "100", months: 60).total_cents, "100% flat is the cap (L-2)"
    assert_raises(Ledger::Error) { request!(1_000, kind: :joint) } # no envelope
    assert_raises(Ledger::Error) { request!(1_000, kind: :joint, destination_envelope_id: @piggy.id) }
    assert_raises(Ledger::Error) { request!(1_000, start_on: Date.new(2026, 9, 1)) }

    pocket = Users::Pocket.find_or_create_for(@tendai, like: @household)
    error = assert_raises(Ledger::Error) do
      Loans::Request.call(household: pocket, user: @tendai, kind: :joint, principal_cents: 100, months: 1,
        destination_envelope_id: env(pocket, "Spending").id)
    end
    assert_match "shared household", error.message
    demo = Households::DemoBuilder.call(user: @rudo)
    assert_raises(Ledger::Error) do
      Loans::Request.call(household: demo, user: @rudo, kind: :personal, principal_cents: 100, months: 1)
    end
  end

  test "L-5: the rate defaults to zero; Dura suggests nothing and charges nothing" do
    loan = Loans::Request.call(household: @household, user: @tendai, kind: :personal, principal_cents: 1_000, months: 2)
    assert_equal 0, loan.rate_bps
    assert_equal 1_000, loan.total_cents
    Loans::Approve.call(loan: loan, user: @rudo)
    assert_equal 1_000, pocket_spending.balance_cents, "the borrower gets the whole principal"
  end

  test "L-1 and L-3: money lent, amount paid to borrower and the flat rate, with the APR (N21)" do
    loan = request!(200_000, months: 12, rate: "10")
    labels = loan.disclosure_lines.map(&:first)
    assert_equal [ "Money lent", "Amount paid to borrower", "Interest rate (flat)" ], labels
    assert_equal "10%, about 18% a year (APR)", loan.disclosure_lines.last.last
    assert_equal({ money_lent_cents: 200_000, amount_paid_to_borrower_cents: 200_000, interest_rate_flat_bps: 1_000, annual_equivalent_bps: 1_800 },
      loan.disclosure.slice(:money_lent_cents, :amount_paid_to_borrower_cents, :interest_rate_flat_bps, :annual_equivalent_bps))
    assert loan.high_annual_rate?, "18% APR is above 5% a year: warns, never blocks (Legal P1-1)"
    assert loan.pending?
    assert_not request!(200_000, months: 12, rate: "0").high_annual_rate?

    json = JSON.parse(Households::Export.new(@household).to_json)["loans"].first
    assert_equal %w[2000.00 2000.00 10.00 18.00],
      json.values_at("money_lent", "amount_paid_to_borrower", "interest_rate_flat_percent", "annual_equivalent_percent")

    assert_equal "0% (no interest)", request!(10_000, months: 2, rate: "0").disclosure_lines.last.last, "never \"about 0% a year\""
  end

  test "N23: the CSV export has a loans section with the L-1 trio and the APR, never pocket data" do
    assert_no_match(/loan_id/, Households::Export.new(@household).to_csv, "no loans, no section")
    phone = personal_loan!(200_000, months: 12)
    repay!(phone, 18_333)
    request!(40_000, user: @rudo, kind: :joint, months: 4, rate: "25", destination_envelope_id: @groceries.id)

    csv = Households::Export.new(@household).to_csv
    entries_part, loans_part = csv.split("\n\n", 2)
    assert_match(/\Aentry_id,/, entries_part)
    rows = CSV.parse(loans_part, headers: true)
    assert_equal Households::Export::LOAN_CSV_HEADER, rows.headers
    assert_equal [ phone.id.to_s, "personal", "Tendai", "Phone", "open", "2000.00", "2000.00", "10.00", "18.00", "2200.00",
      "183.33", "0.00", "2016.67", "2026-11-01", "12" ], rows[0].fields
    assert_equal [ "joint", "household", "pending", "400.00", "400.00", "25.00", "115.00", "500.00", "0.00" ],
      rows[1].fields.values_at(1, 2, 4, 5, 6, 7, 8, 9, 11)
    assert_no_match(/Spending|pocket/i, loans_part)
  end

  test "N22: the first payment is the first month start after today, at the earliest" do
    assert_equal Date.new(2026, 11, 1), request!(1_000, months: 2).start_on, "default"
    assert_equal Date.new(2026, 11, 1), request!(1_000, months: 2, start_on: Date.new(2026, 10, 28)).start_on, "today rounds up"
    error = assert_raises(Ledger::Error) { request!(1_000, months: 2, start_on: Date.new(2026, 10, 1)) }
    assert_equal "The first payment can be 1 Nov 2026 at the earliest, the first month start after today.", error.message

    travel_to Time.zone.local(2026, 11, 1, 9) # on a month start, the next one is a month away
    assert_equal Date.new(2026, 12, 1), Loans::Schedule.earliest_start_on(@household)
    assert_raises(Ledger::Error) { request!(1_000, months: 2, start_on: Date.new(2026, 11, 1)) }
    assert_equal Date.new(2026, 12, 1), request!(1_000, months: 2).start_on
  end

  # --- Payout (N1) -----------------------------------------------------------------

  test "a joint loan moves cash from the piggy to the chosen envelope" do
    loan = joint_loan!(8_000)
    assert loan.open?
    assert_equal 242_000, @piggy.reload.balance_cents
    assert_equal 28_000, @groceries.reload.balance_cents
    entry = loan.events.find_by!(kind: "disbursed").entry
    assert_equal "loan", entry.kind
    assert_equal @tendai, entry.created_by
    assert_equal [ 4_000, 4_000 ], loan.instalments.map(&:amount_cents)
    assert_ledger_consistent(@household)
  end

  test "a personal loan lands in the borrower's pocket through External:loans" do
    loan = personal_loan!
    assert_equal 50_000, @piggy.reload.balance_cents
    assert_equal 200_000, pocket_spending.balance_cents
    assert_equal pocket, loan.pocket
    event = loan.events.find_by!(kind: "disbursed")
    assert_equal [ [ "Envelope", -200_000 ], [ "External", 200_000 ] ],
      event.entry.postings.sort_by(&:amount_cents).map { [ it.account_type, it.amount_cents ] }
    assert_equal @tendai, event.pocket_entry.created_by, "the pocket's book is written as its owner"
    assert_equal pocket, event.pocket_entry.household
    assert_ledger_consistent(@household)
    assert_ledger_consistent(pocket)
    assert_empty LedgerVerifyJob.perform_now
  end

  test "N1: a loan distorts no spend, income, exchange cost or 'saved this month'" do
    before = Ledger::Snapshot.new(@household)
    figures = ->(s) { [ s.spent_by_envelope, s.electronic_cents, s.exchange_cost_cents, s.saved_cents ] }
    expected = figures.(before)
    loan = personal_loan!
    joint = joint_loan!
    repay!(loan, 18_333)
    repay!(joint, 4_000, user: @rudo, from_envelope_id: @groceries.id)
    assert_equal expected, figures.(Ledger::Snapshot.new(@household))
    assert_equal 0, Ledger::Snapshot.new(pocket).electronic_cents, "the pocket shows no income either"
    assert_not @household.spends.exists?
  end

  test "AE4: the piggy card's figures are cash and lent out, and goal progress counts cash only" do
    Ledger::MoveCash.call(household: @household, user: @rudo, from_id: @piggy.id, to_id: @groceries.id, amount_cents: 50_000)
    personal_loan!(120_000, rate: "0", months: 12)
    snapshot = Ledger::Snapshot.new(@household)
    assert_equal 80_000, snapshot.piggy_cents
    assert_equal 120_000, snapshot.lent_out_cents
    assert_equal 27, (snapshot.piggy_pct * 100).round, "27%, not 67%"
    Gamification::Evaluator.new(@household).call
    assert_not @household.piggy_milestones.where("threshold > 27").exists?
  end

  # --- Repaying (R6-R9, AE5, AE9, N10) --------------------------------------------

  test "AE5: Tendai repays from his pocket; the household sees the repayment and the piggy rise, nothing of his pocket" do
    loan = personal_loan!
    3.times { repay!(loan, 18_333) }
    piggy_before = @piggy.reload.balance_cents
    entry = repay!(loan, 18_333)

    assert_equal piggy_before + 18_333, @piggy.reload.balance_cents
    assert_equal @household, entry.household
    assert_equal "Tendai repaid the piggy: Phone, 4 of 12", entry.note
    event = loan.events.where(kind: "repaid").last
    assert_equal "Tendai repaid $183.33 — Phone, 4 of 12", event.summary

    # What the household can see holds nothing about the pocket.
    pocket_balance = Money.format(pocket_spending.balance_cents)
    household_text = [ entry.note, *loan.reload.events.map(&:summary), Households::Export.new(@household).to_json,
      Households::Export.new(@household).to_csv ].join("\n")
    assert_not_includes household_text, pocket_balance
    assert_not_includes household_text, "Spending"
    assert_not @household.postings.exists?(account_id: pocket_spending.id.to_s)
    assert_equal [ @household.id ], Entry.where(id: loan.events.pluck(:entry_id)).distinct.pluck(:household_id)
    assert_ledger_consistent(@household)
    assert_ledger_consistent(pocket)
  end

  test "activity rows and API summaries show loan entries by their note and real amount" do
    loan = personal_loan!
    entry = repay!(loan, 18_333)
    envelopes = @household.envelopes.index_by(&:id)
    row = ApplicationController.helpers.entry_row(entry, household: @household, envelopes: envelopes)
    assert_equal [ "Tendai repaid the piggy: Phone, 1 of 12", "$183.33" ], [ row.title, row.amount ]
    payout = loan.events.find_by!(kind: "disbursed").entry
    row = ApplicationController.helpers.entry_row(payout, household: @household, envelopes: envelopes, context: @piggy)
    assert_equal [ "\u2212$2,000.00", "neg" ], [ row.amount, row.tone ]
    assert_equal "Tendai repaid the piggy: Phone, 1 of 12 ($183.33)", Api::Serializer.new(@household).send(:summary, entry)
  end

  test "only the borrower repays a personal loan; pocket refusals don't leak" do
    loan = personal_loan!
    error = assert_raises(Ledger::Error) { repay!(loan, 100, user: @rudo) }
    assert_equal "Only Tendai can repay this loan, from their pocket.", error.message
  end

  test "a joint loan is repaid from a household envelope into the piggy, by any member" do
    loan = joint_loan!(8_000)
    repay!(loan, 4_000, user: @tendai, from_envelope_id: @transport.id)
    assert_equal 6_000, @transport.reload.balance_cents
    assert_equal 246_000, @piggy.reload.balance_cents
    assert_raises(Ledger::Error) { repay!(loan, 100, user: @rudo, from_envelope_id: @piggy.id) }
    assert_raises(Ledger::Error) { repay!(loan, 100, user: create_user("Chipo"), from_envelope_id: @transport.id) }
    other = create_household(name: "Elsewhere")
    assert_raises(ActiveRecord::RecordNotFound) { repay!(loan, 100, user: @rudo, from_envelope_id: env(other, "Groceries").id) }
    assert_ledger_consistent(@household)
  end

  test "AE9: after $1,100.00 of $2,200.00, paying off early means paying the remaining $1,100.00, which closes it" do
    loan = personal_loan!
    repay!(loan, 110_000)
    assert_equal 110_000, loan.reload.remaining_cents
    error = assert_raises(Ledger::Error) { repay!(loan, 110_001) }
    assert_equal "Only $1,100.00 is left to repay.", error.message
    repay!(loan, 110_000)
    assert loan.reload.closed?
    assert_equal 220_000, loan.total_cents, "the agreed total never changed"
    assert_equal 0, Ledger::Snapshot.new(@household).lent_out_cents
  end

  test "a repayment pays the oldest instalment first; a missed past instalment makes it behind" do
    loan = personal_loan!
    repay!(loan, 20_000)
    rows = loan.reload.schedule.rows
    assert_equal [ 18_333, 1_667, 0 ], rows.first(3).map(&:paid_cents)
    assert_equal 2, loan.next_due.position
    assert_not loan.behind?
    assert_nil loan.behind_since
    travel_to Time.zone.local(2026, 12, 2, 12) do
      assert loan.behind?, "December's instalment is past due and unpaid"
      assert_equal 18_333 * 2 - 20_000, loan.schedule.due_cents
      assert_equal rows[1].due_on, loan.behind_since, "the oldest unpaid past-due instalment, part-paid or not"
    end
    travel_to Time.zone.local(2027, 2, 2, 12) do
      assert_equal rows[1].due_on, loan.reload.behind_since, "still the oldest one, not the latest missed"
    end
  end

  test "R17 / N10: a fully repaid loan closes and shows the interest the household paid itself" do
    loan = personal_loan!(10_000, months: 2, rate: "10")
    repay!(loan, 5_500)
    repay!(loan, 5_500)
    loan.reload
    assert loan.closed?
    assert loan.closed_at
    assert_equal 1_000, loan.interest_paid_cents
    assert_equal %w[requested approved disbursed repaid repaid closed], loan.events.map(&:kind)
    assert_raises(Ledger::Error) { repay!(loan, 1) }
    assert_equal 250_000 + 1_000, @piggy.reload.balance_cents, "the piggy holds the interest more than before"
  end

  # --- Skip, reschedule, forgive (R10, R11, AE3, D4) ------------------------------

  test "AE3: skipping month 4 of 12 ends the plan a month later; the total is unchanged" do
    loan = personal_loan!
    3.times { repay!(loan, 18_333) }
    Loans::Skip.call(loan: loan, user: @tendai)
    loan.reload
    assert_equal Date.new(2027, 3, 1), loan.instalments.find_by(position: 4).due_on
    assert_equal Date.new(2027, 11, 1), loan.instalments.last.due_on
    assert_equal 220_000, loan.instalments.sum(:amount_cents)
    assert_equal 220_000, loan.total_cents
    assert_equal({ "position" => 4, "from" => "2027-02-01", "to" => "2027-03-01" }, loan.events.last.details)
  end

  test "rescheduling spreads what is left over new months; paid instalments stay; total unchanged" do
    loan = personal_loan!
    2.times { repay!(loan, 18_333) }
    repay!(loan, 1_000) # partly into instalment 3
    Loans::Reschedule.call(loan: loan, user: @rudo, months: 24, start_on: Date.new(2027, 1, 15))
    loan.reload
    assert_equal 26, loan.instalments.count
    assert_equal [ 18_333, 18_333 ], loan.instalments.first(2).map(&:amount_cents)
    assert_equal 220_000, loan.instalments.sum(:amount_cents)
    assert_equal Date.new(2027, 2, 1), loan.instalments.find_by(position: 3).due_on, "on the month-start day"
    assert_equal 1_000, loan.schedule.rows[2].paid_cents, "the part payment still counts"
    assert_equal 220_000 - 37_666, loan.remaining_cents
    assert_raises(Ledger::Error) { Loans::Reschedule.call(loan: loan, user: @rudo, months: 61) }
    assert_raises(Ledger::Error) { Loans::Reschedule.call(loan: loan, user: @rudo, months: 3, start_on: Date.new(2026, 8, 1)) }
  end

  test "D4: only a member other than the borrower forgives; forgiving the rest closes the loan" do
    loan = personal_loan!
    error = assert_raises(Ledger::Error) { Loans::Forgive.call(loan: loan, user: @tendai, amount_cents: 1_000) }
    assert_equal "Only someone other than Tendai can forgive this loan.", error.message
    Loans::Forgive.call(loan: loan, user: @rudo, amount_cents: 20_000, note: "Interest's on us")
    loan.reload
    assert_equal 200_000, loan.remaining_cents
    assert_equal 18_337 + 1_663, loan.schedule.rows.last(2).sum(&:forgiven_cents), "forgiveness comes off the end"
    assert_equal 0, loan.schedule.rows.first.forgiven_cents
    assert_raises(Ledger::Error) { Loans::Forgive.call(loan: loan, user: @rudo, amount_cents: 200_001) }
    Loans::Forgive.call(loan: loan, user: @rudo, amount_cents: 200_000)
    assert loan.reload.closed?
    assert_equal 0, loan.interest_paid_cents

    joint = joint_loan!(2_000) # Rudo asked for it
    assert_raises(Ledger::Error) { Loans::Forgive.call(loan: joint, user: @rudo, amount_cents: 100) }
    Loans::Forgive.call(loan: joint, user: @tendai, amount_cents: 100)
  end

  # --- Undo (N11) -------------------------------------------------------------------

  test "undoing a personal repayment from the household undoes the pocket side and reopens the loan" do
    loan = personal_loan!(10_000, months: 1, rate: "0")
    entry = repay!(loan, 10_000)
    assert loan.reload.closed?
    Ledger::Reverse.call(household: @household, user: @rudo, entry_id: entry.id)
    loan.reload
    assert loan.open?
    assert_nil loan.closed_at
    assert_equal 10_000, loan.remaining_cents
    assert loan.events.find_by!(kind: "repaid").pocket_entry.voided?
    assert_equal 10_000, pocket_spending.balance_cents
    assert_equal %w[repayment_undone reopened], loan.events.last(2).map(&:kind)
    assert_ledger_consistent(@household)
    assert_ledger_consistent(pocket)
  end

  test "the borrower can undo a repayment from the pocket; both books go back" do
    loan = personal_loan!
    repay!(loan, 18_333)
    pocket_entry = loan.events.find_by!(kind: "repaid").pocket_entry
    Ledger::Reverse.call(household: pocket, user: @tendai, entry_id: pocket_entry.id)
    assert loan.events.find_by!(kind: "repaid").entry.voided?
    assert_equal 0, loan.reload.paid_cents
    assert_equal 50_000, @piggy.reload.balance_cents
    assert_ledger_consistent(@household)
    assert_ledger_consistent(pocket)
  end

  test "a payout can be undone only from the household and only before any repayment; that cancels the loan" do
    loan = personal_loan!
    payout = loan.events.find_by!(kind: "disbursed")
    error = assert_raises(Ledger::Error) { Ledger::Reverse.call(household: pocket, user: @tendai, entry_id: payout.pocket_entry_id) }
    assert_equal "This loan came from Moyo family. Undo it there.", error.message

    repay!(loan, 100)
    assert_raises(Ledger::Error) { Ledger::Reverse.call(household: @household, user: @rudo, entry_id: payout.entry_id) }
    Ledger::Reverse.call(household: pocket, user: @tendai, entry_id: loan.events.find_by!(kind: "repaid").pocket_entry_id)

    Ledger::Reverse.call(household: @household, user: @rudo, entry_id: payout.entry_id)
    assert_equal "cancelled", loan.reload.status
    assert_equal 250_000, @piggy.reload.balance_cents
    assert_equal 0, pocket_spending.balance_cents
    assert payout.pocket_entry.reload.voided?
    assert_equal "disbursement_undone", loan.events.last.kind
    assert_equal 0, Ledger::Snapshot.new(@household).lent_out_cents
    assert_ledger_consistent(@household)
    assert_ledger_consistent(pocket)
  end

  test "a joint repayment undo reopens the instalment" do
    loan = joint_loan!(8_000)
    entry = repay!(loan, 4_000, user: @rudo, from_envelope_id: @transport.id)
    Ledger::Reverse.call(household: @household, user: @tendai, entry_id: entry.id)
    assert_equal 8_000, loan.reload.remaining_cents
    assert_equal 1, loan.next_due.position
    assert_equal 10_000, @transport.reload.balance_cents
  end

  test "if the pocket side of an undo fails nothing changes and the message says nothing about the pocket" do
    loan = personal_loan!
    entry = repay!(loan, 18_333)
    original = Ledger::Reverse.instance_method(:as_loan_link)
    Ledger::Reverse.define_method(:as_loan_link) { raise Ledger::Error, "Spending has $1,816.67 left." }
    error = assert_raises(Ledger::Error) { Ledger::Reverse.call(household: @household, user: @rudo, entry_id: entry.id) }
    assert_equal "Couldn't undo the loan payment. Nothing changed; try again.", error.message
    assert_not entry.reload.voided?
    assert_equal 18_333, loan.reload.paid_cents
  ensure
    Ledger::Reverse.define_method(:as_loan_link, original) if original
    Ledger::Reverse.send(:private, :as_loan_link)
  end

  test "a pocket in another currency refuses the payout without telling the approver why" do
    other = Users::Pocket.find_or_create_for(@tendai, like: @household)
    other.update!(currency_code: "ZAR", currency_symbol: "R")
    loan = request!
    error = assert_raises(Ledger::Error) { Loans::Approve.call(loan: loan, user: @rudo) }
    assert_equal "Tendai's loan can't be paid out from Moyo family.", error.message
    assert loan.reload.pending?
    assert_equal 250_000, @piggy.reload.balance_cents
    assert_equal 1, @household.entries.count
  end

  test "random loan activity keeps every book balanced" do
    loan = personal_loan!
    joint = joint_loan!(8_000)
    entries = []
    rng = Random.new(7)
    30.times do
      begin
        entries << case rng.rand(4)
        when 0 then repay!(loan, rng.rand(1..20_000))
        when 1 then repay!(joint, rng.rand(1..2_000), user: @rudo, from_envelope_id: @transport.id)
        when 2 then Loans::Skip.call(loan: [ loan, joint ].sample(random: rng), user: @rudo) && nil
        when 3
          victim = entries.compact.select { it.reload.reversible? }.sample(random: rng)
          victim && Ledger::Reverse.call(household: @household, user: @rudo, entry_id: victim.id)
        end
      rescue Ledger::Error
        nil
      end
    end
    [ loan, joint ].each do |l|
      l.reload
      assert_equal l.total_cents, l.instalments.sum(:amount_cents)
      assert_equal l.paid_cents, l.schedule.rows.sum(&:paid_cents)
    end
    assert_ledger_consistent(@household)
    assert_ledger_consistent(pocket)
    assert_empty LedgerVerifyJob.perform_now
    piggy_in = @household.postings.joins(:entry).where(account_type: "Envelope", account_id: @piggy.id.to_s, entries: { kind: "loan" }).sum(:amount_cents)
    assert_equal(-(loan.principal_cents + joint.principal_cents) + loan.paid_cents + joint.paid_cents, piggy_in)
  end
end
