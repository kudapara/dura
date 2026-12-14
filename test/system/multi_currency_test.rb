require "application_system_test_case"

# Multi-currency end to end in a real browser: add a ZiG envelope, change
# US dollars into it, spend from it, and see one total per currency (plus a
# labelled ≈ line) on the table, never a bare sum across currencies.
class MultiCurrencySystemTest < ApplicationSystemTestCase
  setup do
    @household = create_household(name: "Kuda & family")
    @kuda = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 10_000 })
  end

  test "add a ZiG envelope, change USD into it, spend from it, see per-currency totals" do
    sign_in_through_ui @kuda
    assert_selector "#table_header .onhand", text: "$100.00"

    # 1. A ZiG envelope, through the New envelope sheet.
    find("#new-envelope").click
    within "#sheet" do
      fill_in "Name", with: "ZiG market"
      find("details.env-cur summary").click
      select "ZiG", from: "Notes in this envelope"
      click_on "Add envelope"
    end
    assert_envelope "ZiG market", "ZiG0.00"
    assert_equal "ZWG", @household.envelopes.find_by!(name: "ZiG market").currency_code

    # 2. Change $20 of Groceries into ZiG600: the sheet shows the rate.
    open_envelope "Groceries"
    within("#sheet") { click_on "Change money" }
    within "#sheet" do
      fill_in "You handed over", with: "20"
      find_field("Into").find("option", text: /ZiG market/).select_option
      fill_in "You got", with: "600"
      assert_text "30 per $1"
      click_on "Record the change"
    end
    assert_envelope "ZiG market", "ZiG600.00"
    assert_envelope "Groceries", "$80.00"

    # 3. Spend ZiG150 from the ZiG envelope: the sheet's amounts are in ZiG.
    open_envelope "ZiG market"
    within("#sheet") { click_on "Spend" }
    within "#sheet" do
      assert_selector ".spend-hero .cur", text: "ZiG"
      find("#spend_amount").send_keys("150")
      click_on "Record ZiG150.00"
    end
    assert_envelope "ZiG market", "ZiG450.00"

    # 4. The table: one line per currency, and a labelled ≈ in US dollars.
    within "#table_header" do
      assert_selector ".onhand", text: "$80.00"
      assert_selector ".hero-cur", text: "ZiG450.00"
      assert_selector ".approx", text: /≈ \$95\.00 \(ZiG at 30 per \$1, set/
      assert_no_text "$530"
    end
    assert_ledger_consistent @household
  end
end
