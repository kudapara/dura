require "test_helper"

# Legal E-8: the "Don't send me Dura news" link (no sign-in) and the Settings toggle.
class NewsUnsubscribeTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(name: "Mutasa home")
    @kuda = owner_of(@household)
    @rudo = create_user("Rudo")
    @household.memberships.create!(user: @rudo, role: "member")
  end

  def token_for(user) = user.generate_token_for(:news_unsubscribe)
  def update_for(user) = AnnouncementsMailer.product_update_2026_10(user, reply_to: "k@example.test")

  test "the email's link works signed out: confirm page changes nothing, then POST opts out" do
    url = update_for(@kuda).text_part.decoded[%r{http://example\.com/news/unsubscribe\?token=\S+}]
    u = URI(url)

    get "#{u.path}?#{u.query}"
    assert_response :success
    assert_select "h1", "Stop Dura news?"
    assert_no_match @kuda.email_address, response.body
    assert @kuda.reload.news_subscribed?

    post news_unsubscribe_path, params: { token: token_for(@kuda) }
    assert_response :success
    assert_select "h1", "No more Dura news"
    assert_not @kuda.reload.news_subscribed?
    assert @rudo.reload.news_subscribed?
    assert @kuda.digest_subscribed?, "news and the weekly email are separate switches"
  end

  test "it is idempotent: a second click keeps the first opt-out time and still succeeds" do
    post news_unsubscribe_path, params: { token: token_for(@kuda) }
    first = @kuda.reload.news_opted_out_at
    assert first

    travel 1.day do
      post news_unsubscribe_path, params: { token: token_for(@kuda) }
      assert_response :success
      assert_select "h1", "No more Dura news"
    end
    assert_equal first, @kuda.reload.news_opted_out_at
  end

  test "RFC 8058 one-click POST works without a CSRF token or a session" do
    ActionController::Base.allow_forgery_protection = true
    post news_unsubscribe_path(token: token_for(@rudo)), params: "List-Unsubscribe=One-Click",
      headers: { "CONTENT_TYPE" => "application/x-www-form-urlencoded" }
    assert_response :success
    assert_not @rudo.reload.news_subscribed?
    assert @kuda.reload.news_subscribed?
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test "tampered, foreign-purpose and missing tokens are rejected without a 500 and look the same" do
    bodies = []
    [ token_for(@kuda) + "x", token_for(@kuda).reverse, @kuda.generate_token_for(:digest_unsubscribe),
      @kuda.generate_token_for(:magic_login), "", "not-a-token" ].each do |bad|
      get news_unsubscribe_path(token: bad)
      assert_response :not_found
      assert_select "h1", "That link doesn't work"
      bodies << response.parsed_body.at_css(".wrap").to_html

      post news_unsubscribe_path, params: { token: bad }
      assert_response :not_found
    end
    post news_unsubscribe_path
    assert_response :not_found
    assert_equal 1, bodies.uniq.size
    assert [ @kuda, @rudo ].all? { |u| u.reload.news_subscribed? }
  end

  test "a news token does not stop the weekly email" do
    post digest_unsubscribe_path, params: { token: token_for(@kuda) }
    assert_response :not_found
    assert @kuda.reload.digest_subscribed?
  end

  test "settings shows the toggle and switches it off and on, in a household and in a pocket" do
    sign_in_with_household(@kuda, @household)
    get settings_section_path("notifications")
    assert_select "form#dura-news input#dura-news-input[role=switch][checked]"

    patch news_subscription_path, params: { subscribed: "0" }
    assert_redirected_to settings_section_path("notifications", anchor: "dura-news")
    assert_not @kuda.reload.news_subscribed?
    assert @kuda.digest_subscribed?
    follow_redirect!
    assert_select "form#dura-news input#dura-news-input[role=switch]:not([checked])"

    get pocket_path
    patch news_subscription_path, params: { subscribed: true }
    assert @kuda.reload.news_subscribed?
  end

  test "the settings toggle needs a sign-in" do
    patch news_subscription_path, params: { subscribed: false }
    assert_redirected_to new_session_path
    assert @kuda.reload.news_subscribed?
  end
end
