require "application_system_test_case"

# Legal 5.1 / K-4 and 5.4 in a real browser: an existing user is stopped at
# the consent screen before the table, and withdrawing closes the account.
class ConsentSystemTest < ApplicationSystemTestCase
  setup do
    @user = create_user("Rudo")
    @household = create_household(user: @user, name: "Moyo family")
  end

  test "an existing user is stopped at the consent screen at sign-in, before the table" do
    Consent.where(user_id: @user.id).delete_all
    sign_in_through_ui @user

    assert_current_path consent_path
    assert_text Consent.text[:core][:heading]
    assert_no_text "Moyo family's table"
    assert_no_checked_field "core"
    assert_no_checked_field "ai"
    assert_button Consent.text[:core][:button], disabled: true
    assert_selector ".consent-hint", text: "Tick the first box above to continue."

    check "core"
    assert_button Consent.text[:core][:button], disabled: false
    assert_no_selector ".consent-hint"
    uncheck "core"
    assert_button Consent.text[:core][:button], disabled: true
    assert_selector ".consent-hint"

    check "core"
    click_on Consent.text[:core][:button]
    assert_selector ".hh", text: "Moyo family"
    assert @user.reload.core_consent?
    assert_not @user.ai_consent?
  end

  test "Not now signs out and stores nothing" do
    Consent.where(user_id: @user.id).delete_all
    sign_in_through_ui @user
    assert_current_path consent_path
    click_on Consent.text[:core][:decline]
    assert_current_path new_session_path
    assert_equal 0, @user.consents.count

    visit root_path
    assert_no_selector ".hh"
  end

  test "withdrawing from Settings offers the export, signs out and closes the account" do
    sign_in_through_ui @user
    visit settings_path
    click_on "Privacy and AI"
    click_on "Your agreement"

    within "#agreement-withdraw" do
      assert_link "CSV", href: export_path(format: :csv, household_id: @household.id)
      assert_button "Withdraw my agreement", disabled: true
      check "withdraw_confirm"
      click_on "Withdraw my agreement"
    end

    assert_current_path new_session_path
    assert_text "You withdrew your agreement"
    assert @user.reload.disabled?
    assert @user.closure_requested_at

    fill_in "Email", with: @user.email_address
    fill_in "Password", with: "password123"
    click_on "Sign in"
    assert_current_path new_session_path
    assert_no_selector ".hh"
  end
end
