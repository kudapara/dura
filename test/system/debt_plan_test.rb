require "application_system_test_case"

# "Paying off debt" in a phone-sized browser: add two debts from the plan
# page, move the extra slider, and watch the debt-free date come forward.
class DebtPlanTest < ApplicationSystemTestCase
  setup do
    travel_to Time.zone.local(2026, 12, 14, 12)
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
  end

  teardown { travel_back }

  def add_debt(name, balance, rate, minimum)
    click_on "Add a debt"
    within "#sheet" do
      fill_in "What is it?", with: name
      fill_in "How much is owed now?", with: balance
      fill_in "Interest a year (%)", with: rate
      fill_in "Minimum a month", with: minimum
      click_on "Add the debt"
    end
    assert_selector ".debt-row", text: name
  end

  test "add two debts, move the slider, see the date change" do
    sign_in_through_ui @rudo
    visit settings_path
    click_on "Paying off debt"
    assert_selector "#debt-free-by", text: "No debts in the plan yet"

    add_debt "Visa", "1000", "24", "50"
    add_debt "Edgars", "200", "0", "20"
    assert_selector ".debt-list li:first-child", text: "Visa" # highest interest first

    before = find("#debt-free-by").text
    assert_match(/\ADebt-free by \w+ \d{4}\z/, before)
    # Even with no extra, rolling Edgars' $20.00 into Visa beats minimums only.
    assert_selector "#debt-comparison", text: /months sooner/
    comparison = find("#debt-comparison").text
    assert_no_button "Show the plan" # JS sends the form on its own

    page.execute_script(<<~JS)
      const range = document.getElementById("debt_extra_range")
      range.value = "200"
      range.dispatchEvent(new Event("input", { bubbles: true }))
    JS
    assert_no_selector "#debt-free-by", text: before
    assert_no_selector "#debt-comparison", text: comparison
    assert_selector "#debt-comparison", text: /months sooner and \$[\d.]+ less interest than minimums only/
    assert_field "debt_extra", with: "200"
    assert_equal 20_000, @household.reload.debt_plan.extra_cents, "remembered for the household"

    find("label.chip", text: "Smallest balance first").click
    assert_selector ".debt-list li:first-child", text: "Edgars"
    assert_equal "smallest_balance", @household.reload.debt_plan.strategy
  end
end
