require "test_helper"

# Expected income, the month plan and the payday split: the arithmetic is
# plain Ruby, matching is by source and nearby date, and received state comes
# from the ledger (a voided cash-in reopens the date).
class ExpectedIncomesTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 12, 11, 10)
    @household = create_household(name: "Moyo family")
    @kuda = owner_of(@household)
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
    @source = @household.funding_sources.first
    cash_in!(@household, { @groceries => 50_000 })
  end

  teardown { travel_back }

  def income!(name: "Salary", amount_cents: 120_000, expected_on: Date.new(2026, 12, 25), repeat: "monthly", source: @source)
    @household.expected_incomes.create!(name: name, amount_cents: amount_cents, expected_on: expected_on,
      repeat: repeat, funding_source: source, created_by: @kuda)
  end

  def cash_in_on!(date, amount: 100_000, source: @source)
    Ledger::RecordCashIn.call(household: @household, user: @kuda, funding_source_id: source.id,
      cash_cents: amount, splits: { @groceries.id => amount },
      occurred_at: @household.zone.local(date.year, date.month, date.day, 12))
  end

  def occurrence(income, date, household: @household)
    ExpectedIncomes::Occurrences.ensure_for(household, from: date, to: date)
    income.occurrences.find_by!(expected_on: date)
  end

  test "one row per pay date, and ensuring twice adds nothing" do
    salary = income!
    ExpectedIncomes::Occurrences.ensure_for(@household, from: Date.new(2026, 12, 1), to: Date.new(2027, 2, 28))
    assert_equal [ Date.new(2026, 12, 25), Date.new(2027, 1, 25), Date.new(2027, 2, 25) ], salary.occurrences.map(&:expected_on)
    ExpectedIncomes::Occurrences.ensure_for(@household, from: Date.new(2026, 12, 1), to: Date.new(2027, 2, 28))
    assert_equal 3, salary.occurrences.count
  end

  test "a cash-in marks the one expected date received when exactly one fits" do
    salary = income!
    entry = cash_in_on!(Date.new(2026, 12, 26))
    o = occurrence(salary, Date.new(2026, 12, 25))
    assert o.received?
    assert_equal entry.id, o.received_entry_id
  end

  test "another source or a date far away is never matched automatically" do
    salary = income!
    other_source = @household.funding_sources.second
    cash_in_on!(Date.new(2026, 12, 26), source: other_source)
    far = cash_in_on!(Date.new(2027, 6, 10))
    assert_not occurrence(salary, Date.new(2026, 12, 25)).received?
    assert_nil far.received_expected_income
  end

  test "two dates fit, so the person picks; the link and the unlink are theirs" do
    first = income!(name: "Salary A", expected_on: Date.new(2026, 12, 24))
    second = income!(name: "Salary B", expected_on: Date.new(2026, 12, 26))
    entry = cash_in_on!(Date.new(2026, 12, 25))
    o1 = occurrence(first, Date.new(2026, 12, 24))
    o2 = occurrence(second, Date.new(2026, 12, 26))
    assert_not o1.received?
    assert_not o2.received?
    assert_equal 2, ExpectedIncomes::Match.candidates_for(@household, entry).size

    ExpectedIncomes::Match.link(occurrence: o1, entry: entry)
    assert o1.reload.received?
    assert_raises(Ledger::Error) { ExpectedIncomes::Match.link(occurrence: o2, entry: entry) }

    ExpectedIncomes::Match.unlink(o1)
    assert_not o1.reload.received?
    assert_equal entry.id, entry.reload.id
  end

  test "undoing the cash-in reopens the date by itself" do
    salary = income!
    entry = cash_in_on!(Date.new(2026, 12, 25))
    o = occurrence(salary, Date.new(2026, 12, 25))
    assert o.received?
    Ledger::Reverse.call(household: @household, user: @kuda, entry_id: entry.id)
    assert_not o.reload.received?
    assert_equal entry.id, o.received_entry_id, "the link stays as history; only a live entry counts"
  end

  test "a date from another household can't be linked" do
    other = create_household(name: "Other family")
    other_income = other.expected_incomes.create!(name: "Salary", amount_cents: 10_000,
      expected_on: Date.new(2026, 12, 25), repeat: "monthly",
      funding_source: other.funding_sources.first, created_by: owner_of(other))
    o = occurrence(other_income, Date.new(2026, 12, 25), household: other)
    entry = cash_in_on!(Date.new(2026, 12, 25))
    assert_raises(Ledger::Error) { ExpectedIncomes::Match.link(occurrence: o, entry: entry) }
  end

  test "the month plan is expected income minus bills still due, with warnings" do
    @household.bills.create!(name: "Rent", amount_cents: 30_000, due_on: Date.new(2026, 12, 28),
      repeat: "monthly", envelope: @groceries, created_by: @kuda)
    income!(amount_cents: 100_000)
    plan = Planning::Month.new(@household).prepare!
    assert_equal 100_000, plan.expected_cents
    assert_equal 30_000, plan.bills_due_cents
    assert_equal 70_000, plan.left_after_commitments_cents
    assert_empty plan.warnings

    # A bill due before the next income, and more bills than income.
    @household.bills.create!(name: "School", amount_cents: 90_000, due_on: Date.new(2026, 12, 15),
      repeat: "none", envelope: @transport, created_by: @kuda)
    plan = Planning::Month.new(@household).prepare!
    assert plan.over_committed?
    assert_equal(-20_000, plan.left_after_commitments_cents)
    assert_equal %w[over_committed bill_before_income], plan.warnings.map { it[:code] }
    assert_match "School", plan.warnings.last[:message]
  end

  test "a received date still counts in the month's expected income" do
    income!(amount_cents: 80_000, expected_on: Date.new(2026, 12, 12))
    cash_in_on!(Date.new(2026, 12, 12), amount: 80_000)
    plan = Planning::Month.new(@household).prepare!
    assert_equal 80_000, plan.expected_cents
    assert_equal 80_000, plan.received_cents
    assert_equal 0, plan.still_expected_cents
  end

  test "the payday split puts bills first, then budget shortfalls, then the piggy, to the cent" do
    @groceries.update!(monthly_budget_cents: 80_000) # 50_000 in cash: needs 30_000
    @transport.update!(monthly_budget_cents: 20_000) # nothing in cash: needs 20_000
    env(@household, "Gas").update!(monthly_budget_cents: 0)
    env(@household, "Airtime & data").update!(monthly_budget_cents: 0)
    income!(expected_on: Date.new(2026, 12, 25))
    @household.bills.create!(name: "Rent", amount_cents: 10_000, due_on: Date.new(2026, 12, 15),
      repeat: "none", envelope: @groceries, created_by: @kuda)
    @household.bills.create!(name: "Later", amount_cents: 5_000, due_on: Date.new(2026, 12, 30),
      repeat: "none", envelope: @transport, created_by: @kuda)

    plan = Planning::Payday.new(@household, cash_cents: 100_000).call
    assert_equal Date.new(2026, 12, 25), plan[:payday_on]
    assert_equal 100_000, plan[:allocated_cents]
    assert_equal 0, plan[:unallocated_cents]
    by_name = plan[:lines].index_by(&:name)
    # 10,000 set aside for the bill, then the 20,000 left of its budget shortfall.
    assert_equal [ 30_000, :bill ], [ by_name["Groceries"].amount_cents, by_name["Groceries"].reason ]
    assert_equal [ 20_000, :budget ], [ by_name["Transport"].amount_cents, by_name["Transport"].reason ]
    assert_equal 50_000, by_name[@household.piggy.name].amount_cents
    assert_equal :piggy, by_name[@household.piggy.name].reason

    odd = Planning::Payday.new(@household, cash_cents: 99_999).call
    assert_equal 99_999, odd[:lines].sum(&:amount_cents)
    assert_equal 0, odd[:unallocated_cents]

    small = Planning::Payday.new(@household, cash_cents: 5_000).call
    assert_equal [ 5_000 ], small[:lines].map(&:amount_cents)
    assert_equal :bill, small[:lines].first.reason
  end
end
