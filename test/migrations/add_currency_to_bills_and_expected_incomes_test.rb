require "test_helper"
require Rails.root.join("db/migrate/20261214120000_add_currency_to_bills_and_expected_incomes")

# Slice 7's migration, run for real inside the test transaction: bills take
# their envelope's currency, expected incomes their funding source's.
class AddCurrencyToBillsAndExpectedIncomesTest < ActiveSupport::TestCase
  teardown { [ Bill, ExpectedIncome ].each(&:reset_column_information) }

  test "backfills from the envelope and the funding source" do
    household = create_household
    user = owner_of(household)
    zig = household.envelopes.create!(name: "ZiG", currency_code: "ZWG")
    rand = household.funding_sources.create!(name: "FNB Rand", currency_code: "ZAR")
    zig_bill = household.bills.create!(name: "Kombi", envelope: zig, amount_cents: 100, due_on: Date.new(2026, 12, 20), created_by: user)
    usd_bill = household.bills.create!(name: "Rent", envelope: env(household, "Groceries"), amount_cents: 100, due_on: Date.new(2026, 12, 20), created_by: user)
    income = household.expected_incomes.create!(name: "Job", amount_cents: 100, expected_on: Date.new(2026, 12, 20), funding_source: rand, created_by: user)
    ActiveRecord::Base.connection.execute("SET CONSTRAINTS ALL IMMEDIATE")

    migration = AddCurrencyToBillsAndExpectedIncomes.new
    migration.verbose = false
    migration.down
    migration.up

    assert_equal "ZWG", zig_bill.reload.currency_code
    assert_equal "USD", usd_bill.reload.currency_code
    assert_equal "ZAR", income.reload.currency_code
  end
end
