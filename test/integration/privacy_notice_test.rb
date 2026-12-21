require "test_helper"

# Legal and Harvey's section 4: Privacy Notice 1.5 is announced in the app
# (never a block), the reminder switch really switches off, amounts in a
# notification are opt-in, a device's push subscription can be removed (and
# moves with the person on a shared phone), and a withdrawal releases the
# calendar link and the device at once.
class PrivacyNoticeTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(name: "Moyo family")
    @kuda = owner_of(@household)
    @rudo = create_user("Rudo")
    @household.memberships.create!(user: @rudo, role: "member")
  end

  test "the notice shows once per person and dismisses without blocking" do
    sign_in_with_household @kuda, @household
    get root_path
    assert_response :success
    assert_select "#privacy-notice", text: /Privacy Notice to version #{Regexp.escape(Consent::PRIVACY_VERSION)}/
    assert_select "#privacy-notice a[href=?]", privacy_path

    delete privacy_notice_path
    assert_redirected_to root_path
    assert_equal Consent::PRIVACY_VERSION, @kuda.reload.privacy_notice_seen_version

    get root_path
    assert_response :success
    assert_select "#privacy-notice", count: 0

    # Another person sees their own notice: it is per person, not per household.
    sign_in_with_household @rudo, @household
    get root_path
    assert_select "#privacy-notice"
  end

  test "someone who just agreed to the current Privacy Notice is not told it changed" do
    Consent.where(user: @rudo).delete_all # a newcomer who has not agreed yet
    Consents::Grant.call(user: @rudo, kinds: %w[core])
    assert_equal Consent::PRIVACY_VERSION, @rudo.reload.privacy_notice_seen_version
    sign_in_with_household @rudo, @household
    get root_path
    assert_select "#privacy-notice", count: 0
  end

  test "the reminder switch turns reminders off and amounts are opt-in" do
    sign_in_with_household @kuda, @household
    get settings_section_path("notifications")
    assert_response :success
    # Without the hidden companion an unchecked box sends no param at all.
    assert_select "input[type=hidden][name=enabled][value='0']"
    assert_select "input[type=checkbox][name=enabled]"
    assert_select "input[type=hidden][name=show_amounts][value='0']"

    assert_nil @kuda.bill_reminder_opted_out_at
    patch bill_reminders_path, params: { enabled: "0", days_before: "3", at: "08:00", show_amounts: "0" }
    assert_redirected_to settings_section_path("notifications", anchor: "bill-reminders-enabled")
    assert_not_nil @kuda.reload.bill_reminder_opted_out_at
    assert_not @kuda.bill_reminders_subscribed?

    patch bill_reminders_path, params: { enabled: "1", days_before: "3", at: "08:00", show_amounts: "1" }
    assert_nil @kuda.reload.bill_reminder_opted_out_at
    assert @kuda.bill_reminder_show_amounts
  end

  test "a second person on a shared phone takes over the device's subscription" do
    sign_in_as @kuda
    post push_subscriptions_path, params: { endpoint: "https://fcm.googleapis.com/fcm/send/shared", keys: { p256dh: "key-a", auth: "auth-a" } }, as: :json
    assert_response :created
    digest = Digest::SHA256.hexdigest("https://fcm.googleapis.com/fcm/send/shared")
    subscription = WebPushSubscription.find_by!(endpoint_digest: digest)
    assert_equal @kuda, subscription.user

    sign_in_as @rudo
    post push_subscriptions_path, params: { endpoint: "https://fcm.googleapis.com/fcm/send/shared", keys: { p256dh: "key-b", auth: "auth-b" } }, as: :json
    assert_response :created

    assert_equal 1, WebPushSubscription.where(endpoint_digest: digest).count
    assert_equal @rudo, subscription.reload.user
    assert_equal "key-b", subscription.p256dh
  end

  test "signing out removes only this device's subscription" do
    sign_in_as @kuda
    post push_subscriptions_path, params: { endpoint: "https://fcm.googleapis.com/fcm/send/this", keys: { p256dh: "a", auth: "b" } }, as: :json
    other = WebPushSubscription.create!(user: @kuda, endpoint: "https://fcm.googleapis.com/fcm/send/other", p256dh: "a", auth: "b")

    delete session_path
    assert_redirected_to new_session_path

    assert_equal [ other.id ], @kuda.web_push_subscriptions.pluck(:id)
  end

  test "a core withdrawal revokes the calendar link and drops the push subscriptions" do
    @household.memberships.find_by!(user: @rudo).update!(role: "owner") # the owner hands over first
    membership = @household.memberships.find_by!(user: @kuda)
    membership.regenerate_calendar_feed_token!
    WebPushSubscription.create!(user: @kuda, endpoint: "https://fcm.googleapis.com/fcm/send/x", p256dh: "a", auth: "b")

    sign_in_as @kuda
    delete consent_path

    assert @kuda.reload.disabled?
    assert_not membership.reload.calendar_feed_active?
    assert_empty @kuda.web_push_subscriptions
  end
end
