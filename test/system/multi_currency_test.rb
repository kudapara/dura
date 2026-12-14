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
    assert_selector "#table_header .onhand", text: /\$100\s*in envelopes/

    # 1. A ZiG envelope, through the New envelope sheet.
    click_on "New envelope"
    within "#sheet" do
      fill_in "Name", with: "ZiG market"
      find("summary", text: /Currency:/).click
      select "ZiG", from: "Notes in this envelope"
      click_on "Add envelope"
    end
    assert_envelope "ZiG market", "ZiG0"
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
    assert_envelope "ZiG market", "ZiG600"
    assert_envelope "Groceries", "$80"

    # 3. Spend ZiG150 from the ZiG envelope.
    open_envelope "ZiG market"
    within("#sheet") { click_on "Spend" }
    within "#sheet" do
      fill_in "How much?", with: "150"
      fill_in "What for?", with: "Tomatoes"
      click_on "Pay ZiG150"
    end
    assert_envelope "ZiG market", "ZiG450"

    # 4. The table: one line per currency, and a labelled ≈ in US dollars.
    within "#table_header" do
      assert_selector ".onhand.multi", text: "$80 · ZiG450"
      assert_selector ".approx", text: /≈ \$95 \(ZiG at 30 per \$1, set/
      assert_no_text "$530"
    end
    assert_ledger_consistent @household
  end
end
