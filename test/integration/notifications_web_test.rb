require "test_helper"

# The inbox, the bell, "seen" and "open", and Settings > Notifications.
class NotificationsWebTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 2, 10)
    @household = create_household(name: "Moyo family")
    @kuda = owner_of(@household)
    @tari = create_user("Tari")
    @household.memberships.create!(user: @tari, role: "member")
    clear_enqueued_jobs # Tari joining is its own notification (notifications_more_test.rb)
    @groceries = env(@household, "Groceries")
    perform_enqueued_jobs { cash_in!(@household, { @groceries => 100_000, @household.piggy => 50_000 }, user: @kuda) }
    Notification.delete_all
    sign_in_as @kuda
  end

  teardown { travel_back }

  def tari_spends!(amount = 1_200)
    entry = spend!(@household, @groceries, amount, user: @tari)
    perform_enqueued_jobs(only: Notifications::FanOutJob)
    entry
  end

  test "the bell counts what is new, and the inbox reads it" do
    get root_path
    assert_select "#topbar-bell .bell-count[hidden]"

    tari_spends!
    get root_path
    # A spend is news, not something waiting on Kuda: a dot, no number.
    assert_select "#topbar-bell[aria-label='Notifications, something new'] .bell-count[data-dot]:not([hidden])", text: ""
    assert_select "#rail-bell .bell-count[data-dot]"

    loan = Loans::Request.call(household: @household, user: @tari, kind: "personal", principal_cents: 10_000, months: 2)
    perform_enqueued_jobs(only: Notifications::FanOutJob)
    get root_path
    assert_select "#topbar-bell[aria-label='Notifications, 1 waiting for you'] .bell-count", text: "1"
    Loans::Decline.call(loan: loan, user: @kuda)

    get notifications_path
    assert_response :success
    assert_select ".notif-list li.unread .notif-t", text: "Tari recorded a spend from Groceries"
    assert_select ".notif-list .hub-v", text: "$12.00"
    assert @kuda.notifications.all?(&:read_at)

    get root_path
    assert_select "#topbar-bell .bell-count[hidden]"
  end

  test "an empty inbox says so" do
    get notifications_path
    assert_select "#notifications-empty h2", text: "Nothing yet"
  end

  test "what needs the person sits on top until it is dealt with" do
    loan = Loans::Request.call(household: @household, user: @tari, kind: "personal", principal_cents: 10_000, months: 2)
    perform_enqueued_jobs(only: Notifications::FanOutJob)
    tari_spends!

    get notifications_path
    assert_select "#needs-you .notif-t", text: "Tari asked to borrow from the piggy"

    Loans::Approve.call(loan: loan, user: @kuda)
    get notifications_path
    assert_select "#needs-you", count: 0
    assert_select ".notif-t", text: "Tari asked to borrow from the piggy"
  end

  test "seen stops the push, and only for the person's own lines" do
    tari_spends!
    row = @kuda.notifications.first
    post seen_notification_path(row)
    assert_response :no_content
    assert row.reload.seen?

    sign_in_as @tari
    row.update!(seen_at: nil)
    post seen_notification_path(row)
    assert_nil row.reload.seen_at
  end

  test "opening one marks it read, moves to its household and goes to the thing itself" do
    entry = tari_spends!
    row = @kuda.notifications.first
    other = create_household(user: @kuda, name: "Second home")
    post switch_household_path(other)

    get open_notification_path(row, from: "push")
    assert_redirected_to entry_path(entry)
    assert row.reload.read_at
    assert row.opened_at
    follow_redirect!
    assert_response :success

    get open_notification_path(row)
    assert_redirected_to entry_path(entry)
  end

  test "a line whose spend was undone, or someone else's line, opens the inbox instead" do
    entry = tari_spends!
    row = @kuda.notifications.first
    Ledger::Reverse.call(household: @household, user: @tari, entry_id: entry.id)
    get open_notification_path(row)
    assert_redirected_to notifications_path

    get notifications_path
    assert_select "#notifications-empty"

    sign_in_as @tari
    get open_notification_path(row)
    assert_redirected_to notifications_path
  end

  test "settings: a category switch, which spends, quiet hours, the household level and a mute" do
    get settings_section_path("notifications")
    assert_response :success
    assert_select "#notify-needs_you-input[checked]"
    assert_select "#notify-money-input[checked]"
    assert_select "#quiet-hours-input[checked]"
    assert_select "select#level option[selected][value=all]"

    patch notification_settings_path(category: "money"), params: { push: "0" }, as: :turbo_stream
    assert_response :success
    assert_includes response.body, "off for your phone"
    assert_not NotificationPreference.for(@kuda.reload, "money").push

    patch notification_settings_path(category: "money"), params: { spends: "over", spends_over: "20.00" }
    assert_equal 2_000, NotificationPreference.for(@kuda.reload, "money").options["spends_over_cents"]
    patch notification_settings_path(category: "money"), params: { spends: "all", spends_over: "20.00" }
    assert_equal 0, NotificationPreference.for(@kuda.reload, "money").options["spends_over_cents"]

    patch notification_settings_path, params: { quiet_from: "22:00", quiet_to: "06:30" }
    assert_equal [ "22:00", "06:30" ], [ @kuda.reload.quiet_hours_start, @kuda.quiet_hours_end ]
    patch notification_settings_path, params: { quiet_from: "late" }, as: :turbo_stream
    assert_response :unprocessable_entity
    patch notification_settings_path, params: { quiet_hours: "0" }
    assert_not @kuda.reload.quiet_hours_enabled

    membership = @household.memberships.find_by!(user: @kuda)
    patch notification_settings_path, params: { level: "needs_me" }
    assert_equal "needs_me", membership.reload.notifications_level
    patch notification_settings_path, params: { level: "loud" }, as: :turbo_stream
    assert_response :unprocessable_entity

    patch notification_settings_path, params: { mute: "hour" }
    assert_in_delta 1.hour.from_now, membership.reload.notifications_muted_until, 1.second
    get settings_section_path("notifications")
    assert_select "#household-muted"
    patch notification_settings_path, params: { mute: "off" }
    assert_nil membership.reload.notifications_muted_until

    patch notification_settings_path(category: "nonsense"), params: { push: "0" }
    assert_response :unprocessable_entity
  end

  test "a push address must be a real push service, and is stored encrypted" do
    post push_subscriptions_path, params: { endpoint: "https://internal.example/steal", keys: { p256dh: "a", auth: "b" } }, as: :json
    assert_response :unprocessable_entity
    assert_equal 0, WebPushSubscription.count

    post push_subscriptions_path, params: { endpoint: "https://web.push.apple.com/abc", keys: { p256dh: "key-one", auth: "auth-one" } }, as: :json
    assert_response :created
    raw = WebPushSubscription.connection.select_one("SELECT endpoint, p256dh, auth FROM web_push_subscriptions")
    assert_no_match(/apple|key-one|auth-one/, raw.values.join)
    assert_equal "https://web.push.apple.com/abc", WebPushSubscription.last.endpoint

    assert_not WebPushSubscription.push_service_url?("http://fcm.googleapis.com/fcm/send/x")
    assert_not WebPushSubscription.push_service_url?("https://fcm.googleapis.com.evil.example/x")
    assert_not WebPushSubscription.push_service_url?("https://user@fcm.googleapis.com/x")
    assert_not WebPushSubscription.push_service_url?("https://fcm.googleapis.com:8443/x")
    assert WebPushSubscription.push_service_url?("https://updates.push.services.mozilla.com/wpush/v2/abc")
    assert WebPushSubscription.push_service_url?("https://wns2-by3p.notify.windows.com/w/?token=abc")
  end

  test "every signed-in page carries today's push key, so a device on an old key can swap itself" do
    get notifications_path
    assert_select "meta[name=push-key][content=?][data-url=?]", WebPush.vapid_public_key, push_subscriptions_path

    sign_out
    get new_session_path
    assert_select "meta[name=push-key]", count: 0
  end

  test "the asks sit where a notification would have helped" do
    @household.bills.create!(name: "Rent", amount_cents: 30_000, due_on: Date.new(2026, 12, 5), repeat: "monthly",
      envelope: @groceries, created_by: @kuda)
    get bills_path
    assert_select "#push-ask-bills[hidden]"

    sign_in_as @tari
    loan = Loans::Request.call(household: @household, user: @tari, kind: "personal", principal_cents: 10_000, months: 2)
    get loan_path(loan)
    assert_select "#push-ask-loan[hidden]"
    sign_in_as @kuda
    get loan_path(loan)
    assert_select "#push-ask-loan", count: 0
  end
end
