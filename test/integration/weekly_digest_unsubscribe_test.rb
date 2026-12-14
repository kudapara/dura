require "test_helper"

# Unsubscribing from the weekly digest (no sign-in) and the Settings toggle.
class WeeklyDigestUnsubscribeTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(name: "Mutasa home")
    @kuda = owner_of(@household)
    @rudo = create_user("Rudo")
    @household.memberships.create!(user: @rudo, role: "member")
  end

  def token_for(user) = user.generate_token_for(:digest_unsubscribe)

  test "the email's link opens a confirm page that changes nothing, then POST unsubscribes" do
    cash_in!(@household, { env(@household, "Groceries") => 1_000 })
    mail = DigestsMailer.weekly(@kuda, @household, @household.today.beginning_of_week(:monday))
    path = URI(mail.text_part.decoded[%r{http://example\.com(/digest/unsubscribe\?token=\S+)}, 1]).then { |u| "#{u.path}?#{u.query}" }

    get path
    assert_response :success
    assert_select "h1", "Stop the weekly email?"
    assert_no_match @kuda.email_address, response.body
    assert @kuda.reload.digest_subscribed?

    post digest_unsubscribe_path, params: { token: token_for(@kuda) }
    assert_response :success
    assert_select "h1", "You're unsubscribed"
    assert_not @kuda.reload.digest_subscribed?
    assert @rudo.reload.digest_subscribed?
  end

  test "RFC 8058 one-click POST works without a CSRF token or a session" do
    ActionController::Base.allow_forgery_protection = true
    post digest_unsubscribe_path(token: token_for(@rudo)), params: "List-Unsubscribe=One-Click",
      headers: { "CONTENT_TYPE" => "application/x-www-form-urlencoded" }
    assert_response :success
    assert_not @rudo.reload.digest_subscribed?
    assert @kuda.reload.digest_subscribed?
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test "user A's token only ever unsubscribes user A" do
    post digest_unsubscribe_path, params: { token: token_for(@kuda) }
    assert_not @kuda.reload.digest_subscribed?
    assert @rudo.reload.digest_subscribed?
  end

  test "tampered, foreign-purpose and missing tokens are rejected without a 500 and look the same" do
    bodies = []
    [ token_for(@kuda) + "x", @kuda.generate_token_for(:magic_login), "", "not-a-token" ].each do |bad|
      get digest_unsubscribe_path(token: bad)
      assert_response :not_found
      assert_select "h1", "That link doesn't work"
      bodies << response.parsed_body.at_css(".wrap").to_html

      post digest_unsubscribe_path, params: { token: bad }
      assert_response :not_found
    end
    post digest_unsubscribe_path
    assert_response :not_found
    assert_equal 1, bodies.uniq.size
    assert [ @kuda, @rudo ].all? { |u| u.reload.digest_subscribed? }
  end

  test "settings shows the toggle and switches it off and on, in a household and in a pocket" do
    sign_in_with_household(@kuda, @household)
    get settings_section_path("notifications")
    assert_select "form#weekly-email input#weekly-email-input[role=switch][checked]"

    patch digest_subscription_path, params: { subscribed: "0" }
    assert_redirected_to settings_section_path("notifications", anchor: "weekly-email")
    assert_not @kuda.reload.digest_subscribed?
    follow_redirect!
    assert_select "form#weekly-email input#weekly-email-input[role=switch]:not([checked])"

    # The switch saves in place: a Turbo Stream answer updates its status line.
    patch digest_subscription_path, params: { subscribed: "1" }, as: :turbo_stream
    assert_response :success
    assert_match(/weekly-email-status/, response.body)
    assert_match(/Weekly email is on/, response.body)
    assert @kuda.reload.digest_subscribed?

    get pocket_path
    patch digest_subscription_path, params: { subscribed: true }
    assert @kuda.reload.digest_subscribed?
  end

  test "the settings toggle needs a sign-in" do
    patch digest_subscription_path, params: { subscribed: false }
    assert_redirected_to new_session_path
  end
end
