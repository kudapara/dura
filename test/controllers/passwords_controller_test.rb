require "test_helper"

class PasswordsControllerTest < ActionDispatch::IntegrationTest
  setup { @user = User.take }

  test "new" do
    get new_password_path
    assert_response :success
  end

  test "create" do
    post passwords_path, params: { email_address: @user.email_address }
    assert_enqueued_email_with PasswordsMailer, :reset, args: [ @user ]
    assert_redirected_to new_password_path

    follow_redirect!
    assert_select "#reset-sent h1", "Check your email"
  end

  test "create for an unknown user redirects but sends no mail" do
    post passwords_path, params: { email_address: "missing-user@example.com" }
    assert_enqueued_emails 0
    assert_redirected_to new_password_path

    follow_redirect!
    assert_select "#reset-sent h1", "Check your email"
  end

  test "edit" do
    get edit_password_path(@user.password_reset_token)
    assert_response :success
    assert_select "input#password[autocomplete=new-password][minlength='8']"
    assert_select "button.pw-toggle[aria-controls=password][aria-pressed=false]"
    assert_select "input[name=password_confirmation]", 0
  end

  test "edit with invalid password reset token" do
    get edit_password_path("invalid token")
    assert_redirected_to new_password_path

    follow_redirect!
    assert_notice "reset link is invalid"
  end

  test "update" do
    assert_changes -> { @user.reload.password_digest } do
      put password_path(@user.password_reset_token), params: { password: "new-password", password_confirmation: "new-password" }
      assert_redirected_to new_session_path
    end

    follow_redirect!
    assert_notice "Password changed"
  end

  test "update with a too-short password" do
    token = @user.password_reset_token
    assert_no_changes -> { @user.reload.password_digest } do
      put password_path(token), params: { password: "short", password_confirmation: "short" }
      assert_response :unprocessable_entity
    end
    assert_select "#password[aria-invalid=true]"
    assert_select "#password-error", /too short/
  end

  test "update with non matching passwords" do
    token = @user.password_reset_token
    assert_no_changes -> { @user.reload.password_digest } do
      put password_path(token), params: { password: "long-enough", password_confirmation: "different-one" }
      assert_response :unprocessable_entity
    end

    assert_notice "Password confirmation doesn't match Password"
  end

  private
    def assert_notice(text)
      assert_select "div", /#{text}/
    end
end
