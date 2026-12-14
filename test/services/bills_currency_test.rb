require "test_helper"

# Multi-currency slice 7: a bill is in its envelope's currency, an expected
# income in its account's; committed / paid / still due and the month plan
# are per currency, never one summed figure.
class BillsCurrencyTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 12, 3, 9)
    @household = create_household
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    @zig = @household.envelopes.create!(name: "ZiG transport", currency_code: "ZWG")
    @fnb_rand = @household.funding_sources.create!(name: "FNB Rand", currency_code: "ZAR")
    cash_in!(@household, { @groceries => 20_000 })
    cash_in!(@household, { @zig => 90_000 })
  end

  teardown { travel_back }

  def bill!(envelope, cents, name: "Bill")
    @household.bills.create!(name: name, envelope: envelope, amount_cents: cents, due_on: Date.new(2026, 12, 20), created_by: @user)
  end

  test "a bill takes its envelope's currency, and follows the envelope" do
    bill = bill!(@zig, 30_000, name: "Kombi pass")
    assert_equal "ZWG", bill.currency_code
    assert_equal "ZiG300.00", bill.format_money
    bill.update!(envelope: @groceries)
    assert_equal "USD", bill.reload.currency_code
  end

  test "committed, paid and still due are per currency; the plain totals are the home currency's" do
    bill!(@groceries, 5_000, name: "Rent")
    zig_bill = bill!(@zig, 30_000, name: "Kombi pass")
    month = Bills::Month.new(@household).prepare!
    occurrence = month.month_occurrences.find { it.bill_id == zig_bill.id }
    Bills::Pay.call(household: @household, user: @user, occurrence_id: occurrence.id, amount_cents: 10_000)

    month = Bills::Month.new(@household).prepare!
    assert_equal 5_000, month.committed_cents
    assert_equal 5_000, month.still_due_cents
    assert_equal({ committed: 5_000, paid: 0, still_due: 5_000 }, month.totals_by_currency["USD"])
    assert_equal({ committed: 30_000, paid: 10_000, still_due: 20_000 }, month.totals_by_currency["ZWG"])
    assert_equal 80_000, @zig.reload.balance_cents
  end

  test "an expected income arrives in its source's currency, and the plan is per currency" do
    @household.expected_incomes.create!(name: "Rand job", amount_cents: 100_000, expected_on: Date.new(2026, 12, 25),
      funding_source: @fnb_rand, created_by: @user)
    salary = @household.expected_incomes.create!(name: "Salary", amount_cents: 50_000, expected_on: Date.new(2026, 12, 25),
      funding_source: @household.funding_sources.first, created_by: @user)
    assert_equal "USD", salary.currency_code
    bill!(@zig, 30_000)

    plan = Planning::Month.new(@household).prepare!
    assert_equal 50_000, plan.expected_cents, "home currency only, never Rand added to dollars"
    assert_equal 50_000, plan.left_after_commitments_cents
    assert_equal 100_000, plan.by_currency.dig("ZAR", :expected)
    assert_equal(-30_000, plan.by_currency.dig("ZWG", :left_after_commitments))
    assert plan.multi_currency?
  end

  test "a cash-in only answers an expected income of the currency it arrived in" do
    income = @household.expected_incomes.create!(name: "Rand job", amount_cents: 100_000, expected_on: Date.new(2026, 12, 3),
      funding_source: @fnb_rand, created_by: @user)
    usd = Ledger::RecordCashIn.call(household: @household, user: @user, funding_source_id: @fnb_rand.id,
      cash_cents: 1_000, splits: { @groceries.id => 1_000 })
    occurrence = income.occurrences.first
    assert_not occurrence.reload.received?
    assert_raises(Ledger::Error) { ExpectedIncomes::Match.link(occurrence: occurrence, entry: usd) }

    rand = Ledger::RecordCashIn.call(household: @household, user: @user, funding_source_id: @fnb_rand.id,
      electronic_cents: 100_000, electronic_currency_code: "ZAR", cash_cents: 5_400, splits: { @groceries.id => 5_400 })
    assert_equal rand, occurrence.reload.received_entry
  end

  test "the payday plan only splits home-currency cash into home-currency envelopes" do
    @zig.update!(monthly_budget_cents: 50_000)
    @groceries.update!(monthly_budget_cents: 30_000)
    lines = Planning::Payday.new(@household, cash_cents: 50_000).call[:lines]
    assert_not_includes lines.map(&:envelope_id), @zig.id
  end

  test "a single-currency household's bill totals are exactly as before" do
    household = create_household(name: "Plain")
    bill = household.bills.create!(name: "Rent", envelope: env(household, "Groceries"), amount_cents: 5_000,
      due_on: Date.new(2026, 12, 20), created_by: owner_of(household))
    month = Bills::Month.new(household).prepare!
    assert_equal "USD", bill.currency_code
    assert_equal [ 5_000, 0, 5_000 ], [ month.committed_cents, month.paid_cents, month.still_due_cents ]
    assert_not month.multi_currency?
  end
end
