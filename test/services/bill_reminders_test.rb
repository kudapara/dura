require "test_helper"

# Bill nudges: the schedule is the household's calendar, each nudge is sent
# once per channel, a snooze comes back tomorrow, and an opt-out or a dead
# device stops it.
class BillRemindersTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    travel_to Time.zone.local(2026, 12, 2, 8)
    @household = create_household(name: "Moyo family")
    @kuda = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 100_000 })
    @rent = @household.bills.create!(name: "Rent", amount_cents: 30_000, due_on: Date.new(2026, 12, 5),
      repeat: "monthly", envelope: @groceries, created_by: @kuda)
  end

  teardown { travel_back }

  def occurrence(date = Date.new(2026, 12, 5))
    Bills::Occurrences.ensure_for(@household, from: date, to: date)
    @rent.occurrences.find_by!(due_on: date)
  end

  def nudges = BillReminders::Schedule.due_for(@household, @kuda)
  def deliver! = BillReminders::Deliver.call(household: @household, user: @kuda, nudges: nudges)

  # Minitest 6 has no Object#stub, so swap the method and put it back.
  def with_web_push(replacement)
    original = WebPush.method(:deliver)
    WebPush.define_singleton_method(:deliver, replacement)
    yield
  ensure
    WebPush.define_singleton_method(:deliver, original)
  end

  test "how early, the day before and the day itself; nothing in between" do
    assert_equal [ "early" ], nudges.map(&:kind)
    travel_to Time.zone.local(2026, 12, 3, 8)
    assert_empty nudges
    travel_to Time.zone.local(2026, 12, 4, 8)
    assert_equal [ "one_day" ], nudges.map(&:kind)
    travel_to Time.zone.local(2026, 12, 5, 8)
    assert_equal [ "day" ], nudges.map(&:kind)
    travel_to Time.zone.local(2026, 12, 6, 8)
    assert_empty nudges
  end

  test "how early is the person's own setting" do
    @kuda.update!(bill_reminder_days_before: 5)
    travel_to Time.zone.local(2026, 11, 30, 8)
    assert_equal [ "early" ], nudges.map(&:kind)
    travel_to Time.zone.local(2026, 12, 1, 8)
    assert_empty nudges
  end

  test "the day is the household's, not the server's" do
    @household.update!(time_zone: "America/New_York")
    travel_to Time.utc(2026, 12, 5, 2) # 4 Dec, 21:00 in New York
    assert_equal [ "one_day" ], nudges.map(&:kind)
    travel_to Time.utc(2026, 12, 5, 14) # 5 Dec, 09:00 in New York
    assert_equal [ "day" ], nudges.map(&:kind)
  end

  test "a paid or skipped due date stops nudging" do
    Bills::Pay.call(household: @household, user: @kuda, occurrence_id: occurrence.id)
    assert_empty nudges
  end

  test "a retry or a second run never nudges twice" do
    assert_enqueued_emails 1 do
      deliver!
      deliver!
    end
    assert_equal 1, BillReminder.where(channel: "email").count
  end

  test "opting out stops the nudge" do
    @kuda.unsubscribe_from_bill_reminders!
    assert_no_enqueued_emails { deliver! }
    assert_equal 0, BillReminder.count
  end

  test "a non-member is never nudged, and nobody else's household is read" do
    outsider = create_user("Rudo")
    other = create_household(user: outsider, name: "Other family")

    BillReminders::SendJob.perform_now(@household.id, outsider.id, "2026-12-02")

    assert_equal 0, BillReminder.where(user: outsider).count
    assert_equal 0, BillReminder.where(household: other).count
  end

  test "push goes to every device with actions, and a snooze comes back tomorrow" do
    subscription = WebPushSubscription.create!(user: @kuda, endpoint: "https://fcm.googleapis.com/fcm/send/one", p256dh: "a", auth: "b")
    sent = []
    fake = ->(_subscription, payload) { sent << JSON.parse(payload); :ok }

    with_web_push(fake) do
      deliver!
      assert_equal 1, sent.size
      assert_equal "Rent due in 3 days", sent.first["title"]
      assert_equal [ "paid", "snooze" ], sent.first["actions"].map { |a| a["action"] }

      row = BillReminder.find_by!(channel: "push")
      snooze_uri = URI(sent.first["actions"].last["url"])

      travel_to Time.zone.local(2026, 12, 3, 8)
      BillReminders::Deliver.call(household: @household, user: @kuda, nudges: []) # nothing scheduled
      assert_equal 1, sent.size, "not until the snooze date"

      BillReminder.find_by!(id: row.id).snooze!
      travel_to Time.zone.local(2026, 12, 4, 8)
      BillReminders::Deliver.call(household: @household, user: @kuda, nudges: [])
      assert_equal 2, sent.size
      assert_equal "/bill_reminders/snooze", snooze_uri.path
      assert_match(/token=/, snooze_uri.query)
    end
    assert subscription.persisted?
  end

  test "a push body names the bill and the timing, and money only when asked" do
    WebPushSubscription.create!(user: @kuda, endpoint: "https://fcm.googleapis.com/fcm/send/plain", p256dh: "a", auth: "b")
    sent = []
    with_web_push(->(_subscription, payload) { sent << JSON.parse(payload); :ok }) { deliver! }

    assert_equal "Rent due in 3 days", sent.first["title"]
    assert_equal "Due 5 Dec · #{@groceries.label}", sent.first["body"], "a lock screen has bystanders"
  end

  test "the amount in a push body is the person's own choice" do
    @kuda.update!(bill_reminder_show_amounts: true)
    WebPushSubscription.create!(user: @kuda, endpoint: "https://fcm.googleapis.com/fcm/send/amounts", p256dh: "a", auth: "b")
    sent = []
    with_web_push(->(_subscription, payload) { sent << JSON.parse(payload); :ok }) { deliver! }

    assert_equal "#{@household.format_money(occurrence.remaining_cents)} still due · #{@groceries.label}", sent.first["body"]
  end

  test "a dead push subscription is forgotten" do
    subscription = WebPushSubscription.create!(user: @kuda, endpoint: "https://fcm.googleapis.com/fcm/send/gone", p256dh: "a", auth: "b")
    gone = ->(*) { raise WebPush::Gone }

    with_web_push(gone) { deliver! }

    assert_not WebPushSubscription.exists?(subscription.id)
    assert_equal 0, BillReminder.where(channel: "push").count, "the claim is released so a live device can still get it"
  end
end
