require "test_helper"

# Settings is an index of grouped rows and one page per group. Every row
# leads to a page that renders with its own title; account, devices and
# the danger zone carry the pieces people rely on.
class SettingsStructureTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    sign_in_as @rudo
  end

  test "the index lists a row for every section, and each section page renders" do
    get settings_path
    assert_response :success
    SettingsController::SECTIONS.each do |section|
      assert_select "a#settings-row-#{section}[href=?]", settings_section_path(section)
    end
    assert_select ".settings-shell.is-index"

    SettingsController::SECTIONS.each do |section|
      get settings_section_path(section)
      assert_response :success, "#{section} renders"
      assert_select ".settings-shell.has-page"
      assert_select "h1#settings-page-title", 1
      assert_select "a#settings-row-#{section}[aria-current=page]"
    end
  end

  test "an unknown section is not found" do
    get "/settings/nonsense"
    assert_response :not_found
  end

  test "the account page names this device and offers to sign out the others" do
    get account_path
    assert_response :success
    assert_select "#profile"
    assert_select "#devices .badge", "This device"
    assert_select "#sign-out-others", 0, "nothing to sign out with one device"

    @rudo.sessions.create!(user_agent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) Safari", ip_address: "10.0.0.2")
    get account_path
    assert_select "#devices li", 2
    assert_select "#sign-out-others"
  end

  test "deleting the household asks for its exact name" do
    get settings_section_path("danger")
    assert_select "#delete-household [data-controller=match][data-match-expected-value=?]", "Moyo family"
    assert_select "#delete-household input#confirm_name"
    assert_select "#delete-household button[data-match-target=submit]"
  end
end
