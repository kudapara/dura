require "test_helper"

class AuthenticationTest < ActionDispatch::IntegrationTest
  test "every household page requires sign in" do
    [ entries_path, settings_path, coach_path, new_cash_in_path, export_path(format: :csv) ].each do |path|
      get path
      assert_redirected_to new_session_path, "#{path} is public"
    end
  end

  test "signed-out visitors get the public landing page at the root" do
    get root_path
    assert_response :success
    assert_select "h1", count: 1, text: "Know what's left, together."
    assert_select "a.btn.pri[href='#{new_registration_path}']", minimum: 2 # hero and close: the one action
    assert_select "a[href='#{new_session_path}']", minimum: 1
    assert_select ".tbl", 0
    assert_select "link[rel=stylesheet][href*='landing']"
    assert_select "link[rel=stylesheet][href*='application']", 0
    assert_select "link[rel=modulepreload]", 0
    assert_select "script[type=module][src*='landing']", 1
  end

  test "the landing page tells the month with the product and keeps its claims true" do
    get root_path
    assert_select "nav a[href='#how']", text: "How it works"
    assert_equal [ "Cash in", "Envelopes", "Record a spend", "Square up" ], css_select("#how .step h3").map(&:text)
    assert_select "#hero-ui figcaption.sr-only", text: /Moyo household/
    assert_select "#features .tile h3", text: "Mukando, on the record"
    assert_select "#name h2", text: "Named for the granary."
    assert_select "#name img[alt*='granary']"
    assert_select "#trust a[href=?]", privacy_path
    assert_select "#trust h3", text: "Free at present"
    assert_select "img[src*='hero-'], img[src*='app-'], img[src*='ui-']", 0, "old-design screenshots are gone"
    assert_no_match(/[\u2013\u2014]/, response.body.scan(/<main.*<\/main>/m).first)
  end

  test "signed-in members still get their table at the root" do
    household = create_household
    sign_in_as owner_of(household)
    get root_path
    assert_response :success
    assert_select ".tbl"
    assert_select "link[rel=stylesheet][href*='landing']", 0
  end

  test "registering signs in and starts onboarding" do
    post registration_path, params: { user: { first_name: "Kuda", email_address: "kuda@example.test", password: "password123" } }
    assert_redirected_to new_household_path
    # Legal 5.1: the consent screen comes before the first household.
    follow_redirect!
    assert_redirected_to consent_path
    post households_path, params: { name: "Too soon" }
    assert_redirected_to consent_path
    assert_equal 0, Household.where(name: "Too soon").count
    post consent_path, params: { core: "1" }
    assert_redirected_to new_household_path

    post households_path, params: { name: "Kuda & family", envelopes: [ "Groceries", "Transport" ], goal_name: "Car", goal: "500" }
    assert_redirected_to root_path(open: "cash_in")

    household = User.find_by!(email_address: "kuda@example.test").households.first
    assert_equal %w[Groceries Transport], household.envelopes.spendable.order(:position).pluck(:name)
    assert_equal 50_000, household.piggy.goal_cents
  end

  test "signed-in users without a household are sent to onboarding" do
    sign_in_as create_user
    get root_path
    assert_redirected_to new_household_path
  end

  test "magic links sign in once and expire" do
    user = create_user
    token = user.generate_token_for(:magic_login)

    get magic_link_path(token: token)
    assert_response :redirect
    assert_not_equal new_session_path, URI(response.location).path

    delete session_path
    get magic_link_path(token: token)
    assert_redirected_to new_session_path, "a used magic link must not work again"
  end

  test "asking for a magic link does not reveal whether the email exists" do
    create_user(email: "real@example.test")
    assert_enqueued_emails 1 do
      post magic_link_path, params: { email_address: "real@example.test" }
    end
    real = flash[:notice]
    assert_enqueued_emails 0 do
      post magic_link_path, params: { email_address: "nobody@example.test" }
    end
    assert_equal real, flash[:notice]
  end
end
