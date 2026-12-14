require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  setup { @user = User.take }

  test "new" do
    get new_session_path
    assert_response :success
    assert_select "input#email_address[type=email][autocomplete=username][autocapitalize=off][inputmode=email]"
    assert_select "input#password[autocomplete=current-password]"
    assert_select "a#use-magic-link[href=?]", new_session_path(via: "link")
    assert_select "a[href=?]", new_registration_path, text: "Create an account"
  end

  test "the sign-in link form, then the check-your-email state" do
    get new_session_path(via: "link")
    assert_select "form#magic-link-form input#link_email[autocomplete=username]"
    post magic_link_path, params: { email_address: @user.email_address }
    follow_redirect!
    assert_select "#link-sent h2", "Check your email"
  end

  test "create with valid credentials" do
    post session_path, params: { email_address: @user.email_address, password: "password" }

    assert_redirected_to root_path
    assert cookies[:session_id]
  end

  test "create with invalid credentials" do
    post session_path, params: { email_address: @user.email_address, password: "wrong" }

    assert_response :unprocessable_entity
    assert_nil cookies[:session_id]
    assert_select "input#email_address[value=?]", @user.email_address
    assert_select "#password[aria-invalid=true]"
    assert_select "#password-error", /don't match/
  end

  test "destroy" do
    sign_in_as(User.take)

    delete session_path

    assert_redirected_to new_session_path
    assert_empty cookies[:session_id]
  end
end
