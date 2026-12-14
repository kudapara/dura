require "test_helper"

# Settings > Appearance: accent, light/dark and reduced motion are per-user and
# rendered on <html> by the server, so a page load never flashes the wrong theme.
class AppearanceTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(name: "Mutasa home")
    @kuda = owner_of(@household)
    @rudo = create_user("Rudo")
    @household.memberships.create!(user: @rudo, role: "member")
  end

  def html_attrs
    get root_path
    assert_response :success
    html = css_select("html").first
    [ html["data-accent"], html["data-theme"], html["data-motion"] ]
  end

  def theme_colors = css_select('meta[name="theme-color"]').map { [ it["content"], it["media"] ] }

  test "defaults render jacaranda and follow the system, with a theme-color for each scheme" do
    sign_in_with_household(@kuda, @household)
    assert_equal %w[jacaranda system system], html_attrs
    assert_equal [ [ "#F6F8FB", "(prefers-color-scheme: light)" ], [ "#0A0F17", "(prefers-color-scheme: dark)" ] ], theme_colors
  end

  test "saving applies to this user only, everywhere they go" do
    sign_in_with_household(@kuda, @household)
    patch appearance_path, params: { user: { accent: "msasa", appearance: "dark", motion: "reduced", sound_enabled: "0" } }
    assert_redirected_to settings_path(anchor: "appearance")
    @kuda.reload
    assert_equal [ "msasa", "dark", "reduced", false ], [ @kuda.accent, @kuda.appearance, @kuda.motion, @kuda.sound_enabled ]
    assert_equal %w[msasa dark reduced], html_attrs
    assert_equal [ [ "#0A0F17", nil ] ], theme_colors
    get settings_path
    assert_equal %w[msasa dark reduced], [ css_select("html").first["data-accent"], css_select("html").first["data-theme"], css_select("html").first["data-motion"] ]
    sign_out

    sign_in_with_household(@rudo, @household)
    assert_equal %w[jacaranda system system], html_attrs
  end

  test "the Turbo save answers with a status, and a bad value is refused without saving" do
    sign_in_with_household(@kuda, @household)
    patch appearance_path, params: { user: { accent: "kariba" } }, as: :turbo_stream
    assert_response :success
    assert_includes response.body, "appearance-status"
    assert_equal "kariba", @kuda.reload.accent

    patch appearance_path, params: { user: { accent: "neon", appearance: "dark" } }, as: :turbo_stream
    assert_response :unprocessable_entity
    @kuda.reload
    assert_equal [ "kariba", "system" ], [ @kuda.accent, @kuda.appearance ]
  end

  test "Settings shows the Appearance card with every accent and the current choices checked" do
    @kuda.update!(accent: "baobab", appearance: "light")
    sign_in_with_household(@kuda, @household)
    get settings_path
    assert_select "#appearance input[name='user[accent]']", User::ACCENTS.size
    assert_select "#appearance input[name='user[accent]'][value=baobab][checked]"
    assert_select "#appearance input[name='user[appearance]'][value=light][checked]"
    assert_select "#appearance input[role=switch]", 2
    assert_select "#appearance #table-style"
    assert_select "#appearance noscript button", text: "Save appearance"
  end

  test "signed-out pages use jacaranda and the system theme" do
    get new_session_path
    html = css_select("html").first
    assert_equal [ "jacaranda", "system" ], [ html["data-accent"], html["data-theme"] ]
  end
end
