require "application_system_test_case"

# Investments in a phone-sized browser: add a stand from the Money tab, record
# the first instalment with its two charges, watch the sheet add them up, and
# read the totals on the page and the table.
class InvestmentsTest < ApplicationSystemTestCase
  setup do
    travel_to Time.zone.local(2026, 12, 18, 12)
    @household = create_household(user: create_user("Kuda"), name: "Paradzayi family")
    @kuda = owner_of(@household)
    cash_in!(@household, { env(@household, "Groceries") => 200_000 })
  end

  teardown { travel_back }

  test "add a stand, pay the first instalment with a platform fee and a bank charge" do
    sign_in_through_ui @kuda
    navigate_to :money, :investments
    assert_selector ".empty h2", text: "Nothing here yet"

    click_on "Add an investment"
    within "#sheet" do
      fill_in "What is it?", with: "Stand 7001"
      fill_in "Who do you pay?", with: "Rawson Properties"
      fill_in "Full price", with: "16618"
      fill_in "You pay a month", with: "265"
      fill_in "Finish by", with: "2032-12-31"
      click_on "Add it"
    end
    assert_selector "h1", text: "Stand 7001"
    assert_selector "#inv-left", text: "$16,618.00"

    click_on "Record a payment"
    within "#sheet" do
      fill_in "How much went toward it?", with: "500"
      fill_in "Platform fee", with: "16.80"
      fill_in "Bank charge", with: "8.75"
      select "Groceries ($2,000.00)", from: "Paid from"
      assert_selector ".inv-leaves", text: "$525.55 leaves Groceries. It will hold $1,474.45."
      click_on "Record $525.55"
    end
    assert_selector ".flash", text: "Recorded. $16,118.00 left on Stand 7001."
    assert_selector "#inv-paid", text: "$500.00"
    assert_selector "#inv-costs", text: "$25.55"
    assert_selector "#inv-full-cost", text: "$16,643.55"

    visit root_path
    assert_selector "#table-investments", text: "Stand 7001"
    assert_envelope "Groceries", "$1,474.45"
    visit investments_path
    assert_selector ".inv-card", text: "$500.00 paid of $16,618.00"
    click_on "Costs you track"
    assert_selector "#cost-types li", count: 8
  end
end
