require "application_system_test_case"

# Expected income and the payday plan end to end in a phone-sized browser:
# add an expected income from the table, see the plan card, mark a date
# received from the cash-in picker, and have Payday plan fill the cash-in
# split without recording anything.
class ExpectedIncomesTest < ApplicationSystemTestCase
  setup do
    travel_to Time.zone.local(2026, 12, 11, 12)
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
    @source = @household.funding_sources.first
    @cash_in = cash_in!(@household, { @groceries => 50_000 })
  end

  teardown { travel_back }

  def add_income!(amount_cents: 120_000, expected_on: Date.new(2026, 12, 25))
    @household.expected_incomes.create!(name: "Salary", amount_cents: amount_cents, expected_on: expected_on,
      repeat: "monthly", funding_source: @source, created_by: @rudo)
  end

  test "add expected income, see the plan, and mark a date received" do
    sign_in_through_ui @rudo
    visit expected_incomes_path
    assert_text "Nothing expected yet"

    click_on "Add expected income"
    within "#sheet" do
      fill_in "What is it?", with: "Salary"
      fill_in "How much?", with: "1200"
      select @source.name, from: "Where does it come from?"
      fill_in "First expected date", with: "2026-12-25"
      select "Every month", from: "Repeats"
      click_on "Add it"
    end
    assert_selector ".bill-row", text: "Salary"
    assert_selector ".bill-totals .kv", text: /Still expected\s*\$1,200\.00/

    click_on "Salary"
    assert_text "Dates"
    occurrence = @household.expected_income_occurrences.find_by!(expected_on: Date.new(2026, 12, 25))
    within "#expected_income_occurrence_#{occurrence.id}" do
      select @cash_in.id.to_s, from: "entry_id_#{occurrence.id}"
      click_on "Mark received"
    end
    assert_text "Received by the cash-in"
  end

  test "Payday plan fills the split and records nothing" do
    add_income!
    @groceries.update!(monthly_budget_cents: 80_000) # 50,000 in cash: needs 30,000
    @transport.update!(monthly_budget_cents: 20_000)
    entries = @household.entries.count

    sign_in_through_ui @rudo
    visit new_cash_in_path
    fill_in "cash_in_electronic", with: "1000"
    click_on "Payday plan"
    assert_selector "[data-cash-in-target=payday]", text: /Suggested for payday/
    assert_equal "300", find("#split_#{@groceries.id}").value
    assert_equal "200", find("#split_#{@transport.id}").value
    assert_equal entries, @household.entries.count, "the suggestion records nothing"
    assert_selector "[data-cash-in-target=submit]:not([disabled])", text: "Stuff the envelopes"
  end
end
