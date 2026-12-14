require "application_system_test_case"

# Bills end to end in a phone-sized browser: add a bill from the table, pay a
# due date from the Bills page, and see it turn paid with the envelope lighter.
class BillsTest < ApplicationSystemTestCase
  setup do
    travel_to Time.zone.local(2026, 12, 11, 12)
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 50_000 })
  end

  teardown { travel_back }

  test "add a bill, pay it, and the envelope pays the spend" do
    sign_in_through_ui @rudo
    open_menu_item("#bills-entry")
    assert_selector "h1", text: "Bills"
    assert_text "No bills yet"

    click_on "Add a bill"
    within "#sheet" do
      fill_in "What is it?", with: "Rent"
      fill_in "How much?", with: "300"
      select "Groceries", from: "Which envelope pays it?"
      fill_in "First due date", with: "2026-12-05"
      select "Every month", from: "Repeats"
      click_on "Add the bill"
    end
    assert_selector ".bill-row", text: "Rent"
    assert_selector ".lpill.overdue", text: "Overdue"
    assert_selector ".bill-totals .kv", text: /Still due\s*\$300\.00/

    within ".bill-row" do
      click_on "Pay"
    end
    within "#sheet" do
      assert_text "$300.00 still due"
      fill_in "How much?", with: "300"
      click_on "Pay it"
    end
    assert_selector ".lpill.paid", text: "Paid"
    assert_selector ".bill-totals .kv", text: /Paid\s*\$300\.00/
    assert_selector ".bill-totals .kv", text: /Still due\s*\$0\.00/
    assert_equal 20_000, @groceries.reload.balance_cents, "the spend came out of the bill's envelope"
  end
end
