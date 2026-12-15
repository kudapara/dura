require "test_helper"

# Expected income is a plan: its dates step like a bill's (the shared
# RepeatSchedule), and every reference is checked against the household.
class ExpectedIncomeTest < ActiveSupport::TestCase
  setup do
    @household = create_household(name: "Moyo family")
    @kuda = owner_of(@household)
    @source = @household.funding_sources.first
  end

  def build(**attrs)
    @household.expected_incomes.new({ name: "Salary", amount_cents: 120_000,
      expected_on: Date.new(2026, 12, 25), repeat: "monthly", funding_source: @source,
      created_by: @kuda }.merge(attrs))
  end

  test "a monthly date keeps its day across month ends" do
    income = build(expected_on: Date.new(2026, 1, 31))
    assert_equal Date.new(2026, 2, 28), income.occurrence_date(1)
    assert_equal Date.new(2026, 3, 31), income.occurrence_date(2)
    assert_equal [ Date.new(2026, 12, 31), Date.new(2027, 1, 31) ],
      build(expected_on: Date.new(2026, 12, 31)).due_dates_between(Date.new(2026, 12, 1), Date.new(2027, 1, 31))
  end

  test "a one-off has exactly one date" do
    income = build(repeat: "none")
    assert_equal [ Date.new(2026, 12, 25) ], income.due_dates_between(Date.new(2026, 1, 1), Date.new(2027, 12, 31))
    assert_raises(ArgumentError) { income.occurrence_date(1) }
  end

  test "amount and funding source are validated" do
    assert_not build(amount_cents: 0).valid?
    assert_not build(amount_cents: nil).valid?
    other = create_household(name: "Other family")
    assert_not build(funding_source: other.funding_sources.first).valid?
    assert build.valid?
  end

  test "the form amount is currency units" do
    income = build
    income.amount = "1,200.50"
    assert_equal 120_050, income.amount_cents
    assert_equal "1200.50", income.amount
  end
end
