require "application_system_test_case"

# Settings > Appearance in a real browser: a change shows before the save
# returns, then survives a reload.
class AppearanceSystemTest < ApplicationSystemTestCase
  setup do
    @household = create_household(name: "Kuda & family")
    @kuda = owner_of(@household)
  end

  def html_data(key) = evaluate_script("document.documentElement.dataset.#{key}")

  test "picking an accent, a theme and reduced motion applies at once and is saved" do
    sign_in_through_ui @kuda
    visit settings_path
    click_on "Appearance"
    within "#appearance" do
      find("label.theme-opt", text: "Msasa").click
      assert_equal "msasa", html_data("accent")
      find(".seg label", text: "Dark").click
      assert_equal "dark", html_data("theme")
      find("label[for=user_motion]").click
      assert_equal "reduced", html_data("motion")
      assert_selector "#appearance-status", text: "Saved"
    end
    assert_equal "rgb(10, 15, 23)", evaluate_script("getComputedStyle(document.body).backgroundColor")

    visit settings_path
    assert_equal %w[msasa dark reduced], [ html_data("accent"), html_data("theme"), html_data("motion") ]
    @kuda.reload
    assert_equal [ "msasa", "dark", "reduced" ], [ @kuda.accent, @kuda.appearance, @kuda.motion ]
  end
end
