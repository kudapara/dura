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
    navigate_to(:plan, :bills)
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
    assert_selector ".bill-totals .stat", text: /Still due\s*\$300\.00/i

    # Monthly: 5 Dec is overdue, and 5 Jan already shows under Next month.
    assert_selector "#bills-next-month .bill-row", text: "Rent"
    within "#bills-overdue .bill-row" do
      click_on "Pay"
    end
    within "#sheet" do
      assert_text "$300.00 due"
      fill_in "How much?", with: "300"
      click_on "Pay it"
    end
    assert_selector ".lpill.paid", text: "Paid"
    assert_selector ".bill-totals .stat", text: /Paid\s*\$300\.00/i
    assert_selector ".bill-totals .stat", text: /Still due\s*\$0\.00/i
    assert_equal 20_000, @groceries.reload.balance_cents, "the spend came out of the bill's envelope"
  end

  test "paying more than the envelope holds warns first, and offers what it holds" do
    rent = @household.bills.create!(name: "Rent", amount_cents: 80_000, due_on: Date.new(2026, 12, 14), repeat: "monthly",
      envelope: @groceries, created_by: @rudo)
    sign_in_through_ui @rudo
    visit bills_path
    within "#bills-this-week" do
      find("a[aria-label='Pay Rent, due 14 Dec']").click
    end
    within "#sheet" do
      assert_selector "#overdraw-warning", text: "Groceries only holds $500.00. This is $300.00 more."
      assert_button "Pay anyway"
      click_on "Pay $500.00 now"
      assert_no_selector "#overdraw-warning"
      click_on "Pay it"
    end
    assert_selector ".lpill.part", text: "Part paid"
    assert_equal 0, @groceries.reload.balance_cents
    assert_equal 50_000, rent.occurrences.first.paid_cents
  end
end
