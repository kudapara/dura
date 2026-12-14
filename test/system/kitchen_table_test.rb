require "application_system_test_case"

# End-to-end, in a real browser: the PRD's core loop on a phone-sized screen.
class KitchenTableTest < ApplicationSystemTestCase
  test "onboarding, cash in, borrowed spend, settle and undo" do
    visit new_registration_path
    fill_in "First name", with: "Kuda"
    fill_in "Email", with: "kuda@example.test"
    fill_in "Password", with: "password123"
    click_on "Create account"

    # Legal 5.1: the consent screen comes before the first household.
    check "core"
    click_on Consent.text[:core][:button]

    fill_in "Household name", with: "Kuda & family"
    fill_in "goal", with: "400"
    click_on "Lay them out"

    # First visit: the welcome tour, ending on "Put cash in".
    within ".tour-pop" do
      assert_text "Welcome to your table, Kuda"
      click_on "Show me around"
      assert_text "Your cash, at a glance"
      click_on "Next"
      assert_text "One envelope per job"
      click_on "Next"
      assert_text "Snap your receipts"
      click_on "Next"
      assert_text "Ask the coach"
      click_on "Next"
      assert_text "Start with cash in"
      click_on "Put cash in"
    end
    assert_no_selector ".tour-overlay"
    assert_selector "#tour .tour-count", text: "0 of 6 done"

    # The Cash in sheet opens from the last step.
    within "#sheet" do
      assert_text "Cash in"
      fill_in "Sent electronically", with: "420"
      fill_in "Cash in hand", with: "400"
      assert_text "Exchange cost $20.00 (4.8%)"
      click_on "Fill to budget"
      click_on "Rest to piggy"
      assert_text "Every note has a home"
      click_on "Stuff the envelopes"
    end
    assert_selector "#table_header .onhand", text: /\$235\.00\s*in envelopes/
    assert_selector ".stamp.got", text: "First stuffing"
    assert_selector "#tour .tour-count", text: "1 of 6 done"
    assert_selector "#tour li.done", text: "Put cash in"

    open_envelope "Groceries"
    within("#sheet") { click_on "Spend" }
    within "#sheet" do
      fill_in "How much?", with: "35"
      fill_in "What for?", with: "Bread & milk"
      select "Transport ($60.00)", from: "Whose cash did you actually hand over?"
      assert_text "Transport will lend Groceries $35.00"
      click_on "Pay $35.00"
    end
    assert_selector "#ious", text: "Groceries owes Transport $35.00"
    assert_envelope "Transport", "$25.00"

    within("#ious") { click_on "Square up" }
    within("#sheet") { click_on "Move the cash back" }
    assert_no_selector ".iou"
    assert_selector ".stamp.got", text: "All squared up"

    visit entries_path
    assert_selector "#activity_entries li.erow-li", count: 3
    accept_confirm { find("#activity_entries li.erow-li", text: "squared up").find("button[aria-label=Undo]").click }
    assert_text "Undone. Balances updated."
    visit root_path
    assert_selector "#ious", text: "Groceries owes Transport $35.00"
  end

  test "a partner's spend appears live on the other phone" do
    household = create_household(name: "Shared")
    kuda = owner_of(household)
    rudo = create_user("Rudo")
    household.memberships.create!(user: rudo, role: "member")
    groceries = env(household, "Groceries")
    cash_in!(household, { groceries => 10_000 })

    using_session(:kuda) do
      sign_in_through_ui kuda
      assert_envelope "Groceries", "$100.00"
    end

    using_session(:rudo) do
      sign_in_through_ui rudo
      open_envelope "Groceries"
      within("#sheet") { click_on "Spend" }
      within "#sheet" do
        fill_in "How much?", with: "12.50"
        click_on "Pay $12.50"
      end
      assert_envelope "Groceries", "$87.50"
    end

    using_session(:kuda) do
      assert_envelope "Groceries", "$87.50"
      assert_text "Rudo added a spend"
    end
  end

  test "counting cash finds a shortfall and books it" do
    household = create_household
    gas = env(household, "Gas")
    cash_in!(household, { gas => 2_500 })

    sign_in_through_ui owner_of(household)
    open_envelope "Gas"
    within("#sheet") { click_on "Count cash" }
    within "#sheet" do
      fill_in "What you counted", with: "22"
      assert_text "$3.00 less than the app says"
      pick_chip "Lost"
      click_on "Record $3.00 less"
    end
    assert_envelope "Gas", "$22.00"
  end

  test "the sample household is separate and deletable" do
    household = create_household(name: "Real")
    sign_in_through_ui owner_of(household)

    visit settings_path
    click_on "Explore with sample data"
    assert_text "Sample data. Nothing here is real."
    assert_selector ".iou"

    accept_confirm { click_on "Delete it" }
    assert_selector ".hh", text: "Real's table"
  end
end
