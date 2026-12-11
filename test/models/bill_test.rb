require "test_helper"

# Bill recurrence and validation. A bill is a plan: due dates are computed,
# never stored forever into the future, and month ends never drift.
class BillTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @groceries = env(@household, "Groceries")
  end

  def bill(**attrs)
    @household.bills.new({ name: "Rent", amount_cents: 80_000, due_on: Date.new(2026, 1, 31),
      repeat: "monthly", envelope: @groceries, created_by: owner_of(@household) }.merge(attrs))
  end

  test "monthly due dates keep the anchor day across month ends" do
    b = bill
    assert_equal Date.new(2026, 1, 31), b.occurrence_date(0)
    assert_equal Date.new(2026, 2, 28), b.occurrence_date(1)
    assert_equal Date.new(2026, 3, 31), b.occurrence_date(2), "March has 31 days: back to the anchor, not 28"
    assert_equal Date.new(2026, 4, 30), b.occurrence_date(3)
    assert_equal Date.new(2027, 1, 31), b.occurrence_date(12)
  end

  test "weekly adds seven days; yearly clamps a leap day" do
    assert_equal Date.new(2026, 2, 7), bill(repeat: "weekly").occurrence_date(1)
    leap = bill(repeat: "yearly", due_on: Date.new(2024, 2, 29))
    assert_equal Date.new(2025, 2, 28), leap.occurrence_date(1)
    assert_equal Date.new(2028, 2, 29), leap.occurrence_date(4)
  end

  test "a bill that does not repeat has exactly one due date" do
    b = bill(repeat: "none")
    assert_equal Date.new(2026, 1, 31), b.occurrence_date(0)
    assert_raises(ArgumentError) { b.occurrence_date(1) }
  end

  test "due dates in a window are the occurrences that fall inside it" do
    b = bill
    assert_equal [ Date.new(2026, 2, 28) ], b.due_dates_between(Date.new(2026, 2, 1), Date.new(2026, 2, 28))
    assert_equal [ Date.new(2026, 1, 31), Date.new(2026, 2, 28) ], b.due_dates_between(Date.new(2026, 1, 1), Date.new(2026, 3, 1))
    assert_empty b.due_dates_between(Date.new(2025, 12, 1), Date.new(2025, 12, 31)), "nothing before the anchor"
  end

  test "the amount accessor speaks currency units" do
    b = bill
    assert_equal "800", b.amount
    b.amount = "12.50"
    assert_equal 1_250, b.amount_cents
  end

  test "validations: name, positive amount, known repeat, due date, own envelope" do
    assert bill.valid?
    assert_not bill(name: "").valid?
    assert_not bill(amount_cents: 0).valid?
    assert_not bill(amount_cents: -100).valid?
    assert_not bill(repeat: "fortnightly").valid?
    assert_not bill(due_on: nil).valid?
    other = create_household(name: "Other family")
    assert_not bill(envelope: env(other, "Groceries")).valid?, "envelope must belong to the same household"
  end
end
