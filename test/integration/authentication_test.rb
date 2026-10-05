require "test_helper"

class AuthenticationTest < ActionDispatch::IntegrationTest
  test "every household page requires sign in" do
    [ root_path, entries_path, settings_path, coach_path, new_cash_in_path, export_path(format: :csv) ].each do |path|
      get path
      assert_redirected_to new_session_path, "#{path} is public"
    end
  end

  test "registering signs in and starts onboarding" do
    post registration_path, params: { user: { first_name: "Kuda", email_address: "kuda@example.test", password: "password123" } }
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
