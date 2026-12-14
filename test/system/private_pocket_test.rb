require "application_system_test_case"

# Private pocket, end to end in a phone-sized browser: the household pays an
# allowance, the recipient opens Private and finds the cash already in.
class PrivatePocketTest < ApplicationSystemTestCase
  test "pay allowance, open Private, see the cash-in, go back" do
    household = create_household(name: "Kuda & family")
    kuda = owner_of(household)
    household.memberships.create!(user: create_user("Rudo"), role: "member")
    cash_in!(household, { env(household, "Transport") => 6_000 })

    sign_in_through_ui kuda
    open_envelope "Transport"
    within("#sheet") { click_on "Spend" }
    within("#sheet") { click_on "Pay allowance" }
    within "#sheet" do
      assert_text "Pay allowance from"
      pick_chip "Kuda"
      fill_in "How much?", with: "25"
      fill_in "Note (optional)", with: "October"
      click_on "Pay allowance"
    end
    assert_text "Allowance paid to Kuda: $25"
    assert_envelope "Transport", "$35"

    visit settings_path
    click_on "Household"
    click_on "Your private pocket"
    assert_selector ".hh.pocket-mark", text: "Private pocket"
    assert_selector ".pocket-bar", text: "Only you can see this book"
    assert_selector "#table_header .onhand", text: /\$25\s*in envelopes/
    assert_envelope "Spending", "$25"

    visit entries_path
    assert_selector "#activity_entries li", text: "Cashed in from Allowance from Kuda & family"
    assert_no_text "Allowance → Kuda"

    visit root_path
    click_on "Back to Kuda & family"
    assert_selector ".hh", text: "Kuda & family's table"
    assert_no_selector ".pocket-bar"
  end
end
