require "test_helper"

# /styleguide: the design system on the live stylesheets, for signed-in people
# only, never indexed, and free of household data.
class StyleguideTest < ActionDispatch::IntegrationTest
  test "signed out, it asks you to sign in" do
    get styleguide_path
    assert_redirected_to new_session_path
  end

  test "signed in, it shows every accent, envelope colour and the components, and is not indexed" do
    household = create_household(name: "Mutasa home")
    sign_in_with_household(owner_of(household), household)
    get styleguide_path
    assert_response :success
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
    assert_select "meta[name=robots][content=noindex]"
    assert_select "h1", "Styleguide"
    assert_select "input[name=sg-accent]", User::ACCENTS.size
    Envelope::COLORS.each { |key| assert_select ".sg-swatches code", text: "--env-#{key}" }
    assert_select ".env-card[data-state=over]"
    assert_select ".env-card .label", text: "School fees and uniforms for the children"
    assert_select "button.btn.pri[disabled]"
    %w[sm md lg hero].each { |size| assert_select ".money-field.money-#{size} input.inp.money[inputmode=decimal]" }
    assert_select "#sg-money-err[aria-invalid=true][aria-describedby=sg-money-err_error]"
    assert_select "#sg-money-err_error.field-err", "Enter how much you paid."
    assert_no_match "Mutasa home", response.body
  end
end
