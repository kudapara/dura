require "test_helper"

# Bills are a plan, not money: paying records an ordinary spend and links it to
# a due date, undoing the spend reopens it, and nothing moves until a spend is
# recorded.
class BillsTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 12, 11, 10)
    @household = create_household(name: "Moyo family")
    @kuda = owner_of(@household)
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
    cash_in!(@household, { @groceries => 100_000, @transport => 20_000 })
    @rent = @household.bills.create!(name: "Rent", amount_cents: 30_000, due_on: Date.new(2026, 12, 5),
      repeat: "monthly", envelope: @groceries, created_by: @kuda)
  end

  teardown { travel_back }

  def occurrence(date = Date.new(2026, 12, 5), bill = @rent)
    Bills::Occurrences.ensure_for(@household, from: date, to: date)
    bill.occurrences.find_by!(due_on: date)
  end

  def pay!(amount = nil, o = occurrence)
    Bills::Pay.call(household: @household, user: @kuda, occurrence_id: o.id, amount_cents: amount)
  end

  test "paying records a normal spend from the bill's envelope and pays the due date" do
    before = @groceries.reload.balance_cents
    entry = pay!
    assert_equal "spend", entry.kind
    assert_equal before - 30_000, @groceries.reload.balance_cents
    assert_equal @groceries.id, entry.spend.budget_envelope_id
    assert_equal "paid", occurrence.reload.state
    assert_equal 30_000, occurrence.paid_cents
  end

  test "part payment, then the rest; overpaying and paying twice are refused" do
    pay!(10_000)
    assert_equal "part_paid", occurrence.reload.state
    assert_equal 20_000, occurrence.remaining_cents
    assert_raises(Ledger::Error) { pay!(20_001) }
    pay!(20_000)
    assert_equal "paid", occurrence.reload.state
    assert_raises(Ledger::Error) { pay! }
  end

  test "undoing the spend reopens the due date" do
    entry = pay!
    assert_equal "paid", occurrence.reload.state
    Ledger::Reverse.call(household: @household, user: @kuda, entry_id: entry.id)
    assert_equal "unpaid", occurrence.reload.state
    assert_equal 0, occurrence.paid_cents
    assert_equal 30_000, occurrence.remaining_cents
  end

  test "skip hides a due date without moving money; a part payment can't be skipped" do
    o = occurrence
    balance = @groceries.reload.balance_cents
    Bills::Skip.call(occurrence: o)
    assert o.reload.skipped?
    assert_equal "skipped", o.state
    assert_not o.open?
    assert_equal balance, @groceries.reload.balance_cents, "skipping moves nothing"
    Bills::Skip.call(occurrence: o, skip: false)
    assert_not o.reload.skipped?
    pay!(5_000)
    assert_raises(Ledger::Error) { Bills::Skip.call(occurrence: o.reload) }
  end

  test "an existing spend from the bill's envelope can be matched; another envelope's can't" do
    spend = spend!(@household, @groceries, 12_000)
    o = occurrence
    Bills::Match.call(household: @household, user: @kuda, occurrence_id: o.id, entry_id: spend.id)
    assert_equal "part_paid", o.reload.state
    assert_equal 12_000, o.paid_cents
    other = spend!(@household, @transport, 1_000)
    assert_raises(Ledger::Error) do
      Bills::Match.call(household: @household, user: @kuda, occurrence_id: o.id, entry_id: other.id)
    end
    assert_equal 12_000, o.reload.paid_cents, "a refused match changes nothing"
  end

  test "changing the amount updates future unpaid due dates only" do
    o = occurrence
    pay!(5_000, o)
    future = occurrence(Date.new(2027, 1, 5))
    Bills::Edit.call(bill: @rent, attributes: { amount_cents: 35_000 })
    assert_equal 30_000, o.reload.amount_cents, "a part-paid one keeps its amount"
    assert_equal 35_000, future.reload.amount_cents
    assert_equal 35_000, @rent.reload.amount_cents
  end

  test "changing the due date regenerates future due dates and keeps paid ones" do
    paid = occurrence
    pay!(nil, paid)
    stale = occurrence(Date.new(2027, 1, 5))
    Bills::Edit.call(bill: @rent, attributes: { due_on: Date.new(2026, 12, 20) })
    assert BillOccurrence.exists?(paid.id), "a paid due date stays as history"
    assert BillOccurrence.exists?(paid.id)
    assert @rent.occurrences.exists?(due_on: Date.new(2026, 12, 20))
    assert_not BillOccurrence.exists?(stale.id), "unpaid future dates are regenerated from the new anchor"
  end

  test "this one: changes one due date's amount, never below what is paid" do
    o = occurrence
    pay!(10_000, o)
    Bills::EditOccurrence.call(occurrence: o.reload, amount_cents: 40_000)
    assert_equal 40_000, o.reload.amount_cents
    assert_equal 30_000, @rent.reload.amount_cents, "the plan is untouched"
    assert_raises(Ledger::Error) { Bills::EditOccurrence.call(occurrence: o.reload, amount_cents: 5_000) }
  end

  test "this month: committed, paid, still due, and what carried over" do
    fees = @household.bills.create!(name: "School fees", amount_cents: 12_000, due_on: Date.new(2026, 11, 5),
      repeat: "monthly", envelope: @groceries, created_by: @kuda)
    old = occurrence(Date.new(2026, 11, 5), fees)
    pay!(10_000)
    m = Bills::Month.new(@household, at: Time.zone.local(2026, 12, 11, 10)).prepare!
    assert_equal 42_000, m.committed_cents
    assert_equal 10_000, m.paid_cents
    assert_equal 32_000, m.still_due_cents
    assert_equal 12_000, m.carried_over_cents, "November's unpaid fees are still owed"
    assert_includes m.overdue, occurrence
    assert_equal [ old ], m.open_occurrences - m.month_occurrences
  end

  test "another household's due date is not found" do
    other = create_household(name: "Other family")
    assert_raises(ActiveRecord::RecordNotFound) do
      Bills::Pay.call(household: other, user: owner_of(other), occurrence_id: occurrence.id)
    end
  end
end
