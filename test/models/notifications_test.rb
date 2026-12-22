require "test_helper"

# Notifications: who is told, what the inbox and the lock screen say, and
# every reason a push does not go out.
class NotificationsTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 12, 2, 10)
    @household = create_household(name: "Moyo family")
    @kuda = owner_of(@household)
    @tari = create_user("Tari")
    @household.memberships.create!(user: @tari, role: "member")
    clear_enqueued_jobs # Tari joining is its own notification (notifications_more_test.rb)
    @groceries = env(@household, "Groceries")
    @sent = []
    perform_enqueued_jobs { cash_in!(@household, { @groceries => 100_000, @household.piggy => 50_000 }, user: @kuda) }
    Notification.delete_all
    @device = WebPushSubscription.create!(user: @kuda, endpoint: "https://fcm.googleapis.com/fcm/send/kuda", p256dh: "a", auth: "b")
  end

  teardown { travel_back }

  # Minitest 6 has no Object#stub, so swap the method and put it back.
  def with_web_push(replacement = nil)
    sent = @sent
    replacement ||= ->(_subscription, payload, **options) { sent << [ JSON.parse(payload), options ]; :ok }
    original = WebPush.method(:deliver)
    WebPush.define_singleton_method(:deliver, replacement)
    yield
  ensure
    WebPush.define_singleton_method(:deliver, original)
  end

  # Runs the fan-out now and leaves the delayed delivery jobs queued.
  def fan_out!
    perform_enqueued_jobs(only: Notifications::FanOutJob)
  end

  def tari_spends!(amount = 1_200, envelope: @groceries)
    entry = spend!(@household, envelope, amount, user: @tari)
    fan_out!
    entry
  end

  # A moment on the household's own clock (Harare), which quiet hours follow.
  def local(*args) = @household.zone.local(*args)

  def row = @kuda.notifications.newest_first.first
  def push!(notification = row, **options) = with_web_push { Notifications::Push.deliver(notification.reload, **options) }
  def pushed = @sent.map { |payload, _| payload["notification"] }

  test "a partner's spend reaches the other member, never the one who recorded it" do
    entry = tari_spends!

    assert_equal 0, @tari.notifications.count
    assert_equal "spend_recorded", row.kind
    assert_equal "Tari recorded a spend from Groceries", row.text
    assert_equal "$12.00", row.detail
    assert_equal Rails.application.routes.url_helpers.entry_path(entry), row.path
    assert Notifications.badge(@kuda).unread
    assert_equal 0, Notifications.badge(@kuda).needs_you
  end

  test "the push says who and where, and no amount unless the person asked for amounts" do
    tari_spends!

    assert_equal :sent, push!
    assert_equal "Tari recorded a spend", pushed.last["title"]
    assert_equal "From Groceries", pushed.last["body"]
    assert_match %r{/notifications/#{row.id}/open\?from=push\z}, pushed.last["navigate"]
    assert_equal 8030, @sent.last.first["web_push"]
    assert_equal({ ttl: 6.hours.to_i, urgency: "normal", topic: "n#{row.id}" }, @sent.last.last)

    @kuda.update!(bill_reminder_show_amounts: true)
    row.update!(pushed_at: nil)
    push!
    assert_equal "$12.00 from Groceries", pushed.last["body"]
  end

  test "nothing a person typed reaches a push" do
    spend!(@household, @groceries, 500, user: @tari, note: "Surprise for Kuda")
    fan_out!
    push!
    assert_no_match(/Surprise/, @sent.to_json)
    assert_no_match(/Surprise/, row.text)
  end

  test "spends close together are one line and one push" do
    3.times { tari_spends!(1_000) }

    assert_equal 1, @kuda.notifications.count
    assert_equal 3, row.count
    assert_equal "Tari recorded 3 spends", row.text
    assert_equal "$30.00", row.detail

    # Each spend queued a delivery; only the newest one sends.
    with_web_push do
      Notifications::DeliverJob.perform_now(row.id, 1)
      Notifications::DeliverJob.perform_now(row.id, 2)
      assert_empty @sent
      Notifications::DeliverJob.perform_now(row.id, 3)
    end
    assert_equal [ "Tari recorded 3 spends" ], pushed.map { it["title"] }
    assert_equal "In Moyo family", pushed.last["body"]
  end

  test "a spend after the bundle window starts a new line" do
    tari_spends!
    travel 20.minutes
    tari_spends!
    assert_equal 2, @kuda.notifications.count
  end

  test "an undone spend drops out, and a line with nothing left sends nothing" do
    first = tari_spends!(1_000)
    tari_spends!(2_000)
    Ledger::Reverse.call(household: @household, user: @tari, entry_id: first.id)

    assert_equal "Tari recorded a spend from Groceries", row.reload.text
    assert_equal "$20.00", row.detail

    Ledger::Reverse.call(household: @household, user: @tari, entry_id: @household.entries.live.where(kind: "spend").last.id)
    assert_not row.reload.visible?
    assert_equal :gone, push!
    assert_empty @sent
    assert_not Notifications.badge(@kuda).any?
  end

  test "seen in the app means no push, until something new joins" do
    tari_spends!
    row.update!(seen_at: Time.current)
    assert_equal :seen, push!

    travel 1.minute
    tari_spends!
    assert_not row.reload.seen?
    assert_equal :sent, push!
  end

  test "reading it in the inbox means no push" do
    tari_spends!
    row.update!(read_at: Time.current)
    assert_equal :seen, push!
  end

  test "a person with no device gets the inbox line and no push" do
    @device.destroy
    tari_spends!
    assert_equal :no_device, push!
    assert_equal 1, @kuda.notifications.count
  end

  test "the category switch, the household level and a mute each stop the push but not the inbox" do
    tari_spends!
    membership = @household.memberships.find_by!(user: @kuda)

    @kuda.notification_preferences.create!(category: "money", push: false)
    assert_equal :off, push!
    @kuda.notification_preferences.delete_all

    membership.update!(notifications_level: "needs_me")
    assert_equal :off, push!
    membership.update!(notifications_level: "none")
    assert_equal :off, push!
    membership.update!(notifications_level: "all", notifications_muted_until: 1.hour.from_now)
    assert_equal :off, push!

    travel 2.hours
    assert_equal :sent, push!
    assert_equal 1, @kuda.notifications.count
  end

  test "only spends above an amount, but always from an envelope the person keeps" do
    @kuda.notification_preferences.create!(category: "money", options: { "spends_over_cents" => 5_000 })
    transport = env(@household, "Transport")
    perform_enqueued_jobs(only: Notifications::FanOutJob) { cash_in!(@household, { transport => 50_000 }, user: @kuda) }
    Notification.delete_all

    tari_spends!(1_200)
    assert_equal :off, push!

    travel 20.minutes
    tari_spends!(6_000)
    assert_equal :sent, push!

    travel 20.minutes
    transport.update!(owner: @kuda)
    tari_spends!(300, envelope: transport)
    assert_equal :sent, push!
  end

  test "quiet hours hold a push until the morning, and several become one" do
    travel_to local(2026, 12, 2, 22, 30)
    tari_spends!
    first = row
    assert_equal :held, push!(first)
    assert_empty @sent
    assert_equal local(2026, 12, 3, 7), first.reload.held_until
    assert_enqueued_with(job: Notifications::MorningJob, args: [ @kuda.id ])

    travel 30.minutes
    tari_spends!
    assert_equal :held, push!(row)

    travel_to local(2026, 12, 3, 7, 1)
    with_web_push { assert_equal :sent, Notifications::Push.deliver_held(@kuda) }
    assert_equal [ "2 new things in Dura" ], pushed.map { it["title"] }
    assert_match %r{/notifications\z}, pushed.last["navigate"]
    assert @kuda.notifications.all?(&:pushed_at)

    # A second morning job for the same night finds nothing left.
    with_web_push { assert_equal :nothing, Notifications::Push.deliver_held(@kuda) }
    assert_equal 1, @sent.size
  end

  test "one held line goes out as itself, and quiet hours can be switched off" do
    travel_to local(2026, 12, 2, 23)
    tari_spends!
    assert_equal :held, push!
    travel_to local(2026, 12, 3, 7, 1)
    with_web_push { assert_equal :sent, Notifications::Push.deliver_held(@kuda) }
    assert_equal "Tari recorded a spend", pushed.last["title"]

    travel_to local(2026, 12, 3, 23)
    @kuda.update!(quiet_hours_enabled: false)
    tari_spends!
    assert_equal :sent, push!
  end

  test "quiet hours follow the household's clock, across midnight" do
    zone = ActiveSupport::TimeZone["Africa/Harare"]
    assert_nil @kuda.quiet_until(zone.local(2026, 12, 2, 20, 59), zone: zone)
    assert_equal zone.local(2026, 12, 3, 7), @kuda.quiet_until(zone.local(2026, 12, 2, 21), zone: zone)
    assert_equal zone.local(2026, 12, 3, 7), @kuda.quiet_until(zone.local(2026, 12, 3, 6, 59), zone: zone)
    assert_nil @kuda.quiet_until(zone.local(2026, 12, 3, 7), zone: zone)
    @kuda.update!(quiet_hours_start: "13:00", quiet_hours_end: "14:00")
    assert_equal zone.local(2026, 12, 3, 14), @kuda.quiet_until(zone.local(2026, 12, 3, 13, 30), zone: zone)
  end

  test "the daily cap leaves the rest in the inbox, and never touches what needs the person" do
    Notifications::DAILY_CAP.times do |i|
      travel 20.minutes
      tari_spends!(100 + i)
      assert_equal :sent, push!
    end
    travel 20.minutes
    tari_spends!
    assert_equal :capped, push!
    assert_equal Notifications::DAILY_CAP + 1, @kuda.notifications.count

    loan = Loans::Request.call(household: @household, user: @tari, kind: "personal", principal_cents: 10_000, months: 2)
    fan_out!
    assert_equal :sent, push!(@kuda.notifications.find_by!(subject: loan))
  end

  test "a loan request waits under Needs you for whoever can approve, and the answer goes back" do
    loan = Loans::Request.call(household: @household, user: @tari, kind: "personal", principal_cents: 10_000, months: 2)
    fan_out!

    assert_equal 0, @tari.notifications.count
    request = @kuda.notifications.find_by!(kind: "loan_requested")
    assert request.needs_you?
    assert_equal "Tari asked to borrow from the piggy", request.text
    push!(request)
    assert_equal "A loan request needs you", pushed.last["title"]
    assert_equal "Tari asked to borrow from the piggy", pushed.last["body"]

    Loans::Approve.call(loan: loan, user: @kuda)
    fan_out!
    assert_not request.reload.needs_you?
    answer = @tari.notifications.find_by!(kind: "loan_answered")
    assert_equal "Kuda approved your loan", answer.text
    assert_equal 0, @kuda.notifications.where(kind: "loan_answered").count
  end

  test "a loan answered before the push goes out sends nothing" do
    loan = Loans::Request.call(household: @household, user: @tari, kind: "personal", principal_cents: 10_000, months: 2)
    fan_out!
    Loans::Decline.call(loan: loan, user: @kuda)
    fan_out!
    assert_equal :gone, push!(@kuda.notifications.find_by!(kind: "loan_requested"))
    assert_equal "Kuda declined your loan request", @tari.notifications.find_by!(kind: "loan_answered").text
  end

  test "a receipt that has been read tells the person who sent it, and nobody else" do
    scan = @household.receipt_scans.create!(user: @kuda, source: "camera", status: "ready", merchant: "Pick n Pay", email_text: "x")
    Notifications.publish(:receipt_read, subject: scan, household: @household)
    fan_out!

    assert_equal 0, @tari.notifications.count
    assert_equal "Pick n Pay is ready to check", row.text
    assert row.needs_you?
    push!
    assert_equal "Your receipt is ready to check", pushed.last["title"]
    assert_no_match(/Pick n Pay/, @sent.to_json)

    scan.update!(status: "confirmed")
    assert_not row.reload.needs_you?
  end

  test "a bill nudge also sits in the inbox until the bill is paid" do
    rent = @household.bills.create!(name: "Rent", amount_cents: 30_000, due_on: Date.new(2026, 12, 5), repeat: "monthly",
      envelope: @groceries, created_by: @kuda)
    with_web_push(->(*, **) { :ok }) do
      BillReminders::Deliver.call(household: @household, user: @kuda, nudges: BillReminders::Schedule.due_for(@household, @kuda))
    end

    bill = @kuda.notifications.find_by!(kind: "bill_due")
    assert_equal "Rent is due in 3 days", bill.text
    assert bill.needs_you?

    travel_to Time.zone.local(2026, 12, 4, 10)
    bill.update!(read_at: Time.current)
    with_web_push(->(*, **) { :ok }) do
      BillReminders::Deliver.call(household: @household, user: @kuda, nudges: BillReminders::Schedule.due_for(@household, @kuda))
    end
    assert_equal 1, @kuda.notifications.where(kind: "bill_due").count
    assert_equal "Rent is due tomorrow", bill.reload.text
    assert bill.unread?

    Bills::Pay.call(household: @household, user: @kuda, occurrence_id: rent.occurrences.find_by!(due_on: Date.new(2026, 12, 5)).id)
    assert_not bill.reload.needs_you?
  end

  test "a private pocket and the sample household tell nobody" do
    pocket = Users::Pocket.find_or_create_for(@tari, like: @household)
    pocket.envelopes.create!(name: "Mine", kind: "envelope", color: "teal", position: 1) if pocket.envelopes.spendable.none?
    perform_enqueued_jobs(only: Notifications::FanOutJob) do
      cash_in!(pocket, { pocket.envelopes.spendable.first => 5_000 }, user: @tari)
    end
    assert_equal 0, Notification.count

    demo = create_household(user: create_user("Demo"), name: "Sample")
    demo.update_columns(demo: true)
    assert_nil Notifications.publish(:cash_in, subject: @household.entries.first, household: demo, actor: @tari)
    assert_no_enqueued_jobs(only: Notifications::FanOutJob)
  end

  test "someone who has left the household is not pushed about it" do
    tari_spends!
    @household.memberships.find_by!(user: @kuda).destroy
    assert_equal :off, push!
  end

  test "a device the push service no longer knows is forgotten" do
    tari_spends!
    with_web_push(->(*, **) { raise WebPush::Gone }) { assert_equal :failed, Notifications::Push.deliver(row) }
    assert_equal 0, @kuda.web_push_subscriptions.count
    assert_nil row.reload.pushed_at
  end

  test "old lines are pruned after 90 days" do
    tari_spends!
    travel 91.days
    assert_equal 1, Notification.prune
  end
end
