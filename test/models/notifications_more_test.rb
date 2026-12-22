require "test_helper"
require "test_helpers/fake_coach_llm"

# Notifications, phases 2 and 3: dates, envelopes and goals, shopping lists,
# savings groups, account and security notices, the coach, and the one email
# for something that has waited a day.
class NotificationsMoreTest < ActiveSupport::TestCase
  include FakeCoachLlm
  include ActionMailer::TestHelper

  setup do
    travel_to Time.zone.local(2026, 12, 2, 10)
    @household = create_household(name: "Moyo family")
    @kuda = owner_of(@household)
    @tari = create_user("Tari")
    @household.memberships.create!(user: @tari, role: "member")
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
    perform_enqueued_jobs { cash_in!(@household, { @groceries => 100_000, @transport => 5_000, @household.piggy => 50_000 }, user: @kuda) }
    Notification.delete_all
    clear_enqueued_jobs
    ActionMailer::Base.deliveries.clear
    @sent = []
  end

  teardown { travel_back }

  def with_web_push
    sent = @sent
    original = WebPush.method(:deliver)
    WebPush.define_singleton_method(:deliver, ->(_subscription, payload, **options) { sent << [ JSON.parse(payload), options ]; :ok })
    yield
  ensure
    WebPush.define_singleton_method(:deliver, original)
  end

  def fan_out! = perform_enqueued_jobs(only: Notifications::FanOutJob)
  def device!(user) = WebPushSubscription.create!(user: user, endpoint: "https://fcm.googleapis.com/fcm/send/#{user.id}", p256dh: "a", auth: "b")
  def rows(user, kind = nil) = (kind ? user.notifications.where(kind: kind.to_s) : user.notifications).newest_first.to_a
  def row(user, kind) = rows(user, kind).first
  def push!(notification, **options) = with_web_push { Notifications::Push.deliver(notification.reload, **options) }
  def pushed = @sent.map { |payload, _| payload["notification"] }
  def today = @household.today

  # ---- dates ----

  test "income expected today is asked about that evening, until a cash-in is matched to it" do
    income = @household.expected_incomes.create!(name: "Salary", amount_cents: 120_000, expected_on: today, repeat: "monthly",
      funding_source: @household.funding_sources.first, created_by: @kuda)
    Notifications::Dates.household_morning(@household, today)
    fan_out!
    assert_empty rows(@kuda, :income_expected), "the morning says nothing about income"

    2.times { Notifications::Dates.household_evening(@household, today) }
    fan_out!
    line = row(@kuda, :income_expected)
    assert_equal 1, rows(@kuda, :income_expected).size, "running the slot twice tells nobody twice"
    assert_equal 1, rows(@tari, :income_expected).size
    assert_equal "Did Salary arrive?", line.text
    assert line.needs_you?
    assert_equal Rails.application.routes.url_helpers.expected_income_path(income), line.path

    device!(@kuda)
    assert_equal :sent, push!(line)
    assert_equal "Did your income arrive?", pushed.last["title"]
    assert_no_match(/Salary|1,200/, pushed.last.to_json, "a typed name and the amount stay off the lock screen")

    cash_in!(@household, { @groceries => 120_000 }, user: @kuda) # the only income it could be: matched by itself
    assert Notification.find(line.id).subject.received?
    assert_not Notification.find(line.id).needs_you?
    assert_equal :gone, push!(row(@tari, :income_expected))
  end

  test "a piggy loan payment: the borrower on the day, the household the morning after" do
    loan = Loans::Request.call(household: @household, user: @tari, kind: "personal", principal_cents: 30_000, months: 3, rate_bps: 0)
    Loans::Approve.call(loan: loan, user: @kuda)
    Notification.delete_all
    clear_enqueued_jobs
    due = loan.reload.schedule.rows.first.due_on

    travel_to @household.zone.local(due.year, due.month, due.day, 8)
    Notifications::Dates.household_morning(@household, due)
    fan_out!
    assert_empty rows(@kuda, :loan_instalment_due), "only whoever repays is asked"
    line = row(@tari, :loan_instalment_due)
    assert_equal "A piggy loan payment is due today", line.text
    assert line.needs_you?
    assert_equal "$100.00", line.detail

    travel_to @household.zone.local(due.year, due.month, due.day, 8) + 1.day
    Notifications::Dates.household_morning(@household, due + 1)
    fan_out!
    assert_equal "Your piggy loan payment is overdue", row(@tari, :loan_instalment_missed).text
    assert_equal "Tari's piggy loan payment is overdue", row(@kuda, :loan_instalment_missed).text
    assert_equal 1, rows(@tari, :loan_instalment_due).size, "yesterday's line is not repeated"
  end

  test "a bill whose envelope cannot cover it says so" do
    bill = @household.bills.create!(name: "Rent", amount_cents: 30_000, due_on: Date.new(2026, 12, 5), repeat: "monthly",
      envelope: @transport, created_by: @kuda)
    Bills::Occurrences.ensure_for(@household, from: today, to: today + 10)
    occurrence = bill.occurrences.find_by!(due_on: Date.new(2026, 12, 5))
    assert occurrence.short?
    line = Notifications::Inbox.bump(user: @kuda, kind: Notifications::Kinds::BillDue, subject: occurrence, household: @household)
    assert_equal "Rent is due in 3 days and the envelope is short", line.text

    bill.update!(envelope: @groceries)
    assert_equal "Rent is due in 3 days", Notification.find(line.id).text
  end

  # ---- money ----

  test "an envelope that runs out is told once a month, to everyone but the spender" do
    spend!(@household, @transport, 2_000, user: @tari)
    fan_out!
    assert_empty rows(@kuda, :envelope_ran_out), "money is left"

    spend!(@household, @transport, 3_000, user: @tari)
    fan_out!
    line = row(@kuda, :envelope_ran_out)
    assert_equal "Transport has run out", line.text
    assert_empty rows(@tari, :envelope_ran_out)

    perform_enqueued_jobs(only: Notifications::FanOutJob) { cash_in!(@household, { @transport => 1_000 }, user: @kuda) }
    spend!(@household, @transport, 1_000, user: @tari)
    fan_out!
    assert_equal 1, rows(@kuda, :envelope_ran_out).size, "once per envelope per month"
  end

  test "an envelope that spends another's cash is told as borrowing" do
    spend!(@household, @transport, 1_500, cash: @groceries, user: @tari)
    fan_out!
    assert_equal "Transport is borrowing from Groceries", row(@kuda, :envelope_ran_out).text
  end

  test "a goal reached is told to everyone but whoever filled it" do
    piggy = @household.piggy
    piggy.update!(goal_cents: 60_000, goal_name: "School fees")
    Ledger::MoveCash.call(household: @household, user: @tari, from_id: @groceries.id, to_id: piggy.id, amount_cents: 10_000)
    perform_enqueued_jobs(only: Gamification::EvaluateJob)
    fan_out!
    line = row(@kuda, :goal_reached)
    assert_equal "Goal reached: School fees", line.text
    assert_empty rows(@tari, :goal_reached)

    device!(@kuda)
    assert_equal :sent, push!(line)
    assert_equal "A savings goal was reached", pushed.last["title"]
    assert_no_match(/600|School fees/, pushed.last.to_json)
  end

  # ---- shopping ----

  test "items added to a list reach the phone of whoever is in the shop" do
    list = @household.grocery_lists.create!(name: "Month-end", envelope: @groceries, created_by: @kuda)
    salt = Groceries::AddItem.call(list: list, user: @kuda, name: "Salt")
    fan_out!
    Notification.delete_all
    device!(@kuda)

    Groceries::AddItems.call(list: list, user: @tari, items: [ { name: "Rice" }, { name: "Beans" } ])
    Groceries::AddItem.call(list: list, user: @tari, name: "Milk")
    fan_out!
    line = row(@kuda, :list_items_added)
    assert_equal 1, rows(@kuda, :list_items_added).size, "additions close together are one line"
    assert_equal "Tari added 3 items to Month-end", line.text
    assert_equal :off, push!(line), "Kuda is not shopping"

    Groceries::Tick.call(item: salt, user: @kuda)
    assert_equal :sent, push!(line)
    assert_equal "Tari added to your shopping list", pushed.last["title"]
    assert_no_match(/Rice|Month-end/, pushed.last.to_json, "typed names stay off the lock screen")

    line.update!(pushed_at: nil)
    salt.update!(ticked_at: 3.hours.ago)
    assert_equal :off, push!(line)
    NotificationPreference.create!(user: @kuda, category: "shopping", options: { "all_lists" => true })
    @kuda.notification_preferences.reset
    assert_equal :sent, push!(Notification.find(line.id))
  end

  # ---- savings groups ----

  test "a savings group entry waits on the member it names, with no household and no amount" do
    group, sisters = mukando_group!
    keeper, tsitsi = sisters["Chipo"], sisters["Tsitsi"]
    start_cycle!(group, keeper)
    cash = location!(group, keeper, keeper, "Chipo's tin")
    clear_enqueued_jobs
    entry = contribute!(group, keeper, tsitsi, 0, cash)
    fan_out!

    line = row(tsitsi, :mukando_confirm)
    assert_nil line.household_id
    assert_equal "Sisters circle", line.place
    assert_equal "Sisters circle: an entry is waiting for you to confirm", line.text
    assert_nil line.detail
    assert line.needs_you?
    assert_empty rows(keeper, :mukando_confirm), "the keeper recorded it"

    device!(tsitsi)
    tsitsi.update!(bill_reminder_show_amounts: true)
    assert_equal :sent, push!(line)
    assert_equal "A savings group entry needs you", pushed.last["title"]
    assert_no_match(/\d{2,}|Chipo|Tsitsi/, pushed.last.slice("title", "body").to_json, "never an amount or a member's name")

    dispute!(entry, tsitsi)
    fan_out!
    assert_not line.reload.needs_you?
    assert_equal "Sisters circle: an entry was disputed", row(keeper, :mukando_disputed).text
    assert_empty ActionMailer::Base.deliveries
    assert_no_enqueued_jobs(only: Notifications::FallbackJob)
  end

  test "each group has its own switch, and a member who left is told nothing" do
    group, sisters = mukando_group!
    keeper, tsitsi = sisters["Chipo"], sisters["Tsitsi"]
    start_cycle!(group, keeper)
    cash = location!(group, keeper, keeper, "Chipo's tin")
    contribute!(group, keeper, tsitsi, 0, cash)
    fan_out!
    line = row(tsitsi, :mukando_confirm)
    device!(tsitsi)

    mem(group, tsitsi).update!(notifications_level: "none")
    assert_equal :off, push!(line)
    mem(group, tsitsi).update!(notifications_level: "needs_me")
    assert Notifications::Push.allowed?(Notification.find(line.id))

    mem(group, tsitsi).update_columns(withdrawn_at: Time.current)
    assert_equal :off, push!(Notification.find(line.id))
  end

  test "contribution day tells the members who still owe, and the member whose turn is next" do
    group, sisters = mukando_group!(day: 5)
    keeper, tsitsi, rudo = sisters["Chipo"], sisters["Tsitsi"], sisters["Rudo"]
    start_cycle!(group, keeper, month: Date.new(2026, 12, 1))
    cash = location!(group, keeper, keeper, "Chipo's tin")
    contribute!(group, keeper, rudo, 0, cash)
    Notification.delete_all
    clear_enqueued_jobs

    day = Date.new(2026, 12, 5)
    travel_to group.zone.local(2026, 12, 5, 8)
    Notifications::Dates.group_morning(group, day - 1)
    assert_no_enqueued_jobs(only: Notifications::FanOutJob)
    2.times { Notifications::Dates.group_morning(group, day) }
    fan_out!

    assert_equal "Sisters circle: your contribution for December is due", row(tsitsi, :mukando_contribution_due).text
    assert_equal 1, rows(tsitsi, :mukando_contribution_due).size
    assert_empty rows(rudo, :mukando_contribution_due), "hers is already recorded"
    assert_equal "Sisters circle: your payout turn is next, on 5 January", row(tsitsi, :mukando_payout_next).text
    assert_empty rows(rudo, :mukando_payout_next)
  end

  # Legal (2026-12-22): the 2026-10-29 group text promised the asks, not date
  # reminders. A member who agreed to it starts at "needs_me"; one who agrees
  # to the current text starts at "all".
  test "a member on the old group consent is pushed the asks but not the date reminders" do
    assert_equal "needs_me", Mukando::Member.column_defaults["notifications_level"]
    group, sisters = mukando_group!(day: 5)
    keeper, tsitsi, rudo = sisters["Chipo"], sisters["Tsitsi"], sisters["Rudo"]
    assert_equal "all", mem(group, tsitsi).notifications_level, "she agreed to the current text"
    mem(group, tsitsi).update_columns(consent_version: "dura-mukando-2026-10-29", notifications_level: "needs_me")
    start_cycle!(group, keeper, month: Date.new(2026, 12, 1))
    cash = location!(group, keeper, keeper, "Chipo's tin")
    [ tsitsi, rudo ].each { |user| device!(user) }

    travel_to group.zone.local(2026, 12, 5, 8)
    Notifications::Dates.group_morning(group, Date.new(2026, 12, 5))
    fan_out!
    assert_equal :off, push!(row(tsitsi, :mukando_contribution_due)), "in the app, but not on her phone"
    assert_equal :sent, push!(row(rudo, :mukando_contribution_due))

    contribute!(group, keeper, tsitsi, 0, cash)
    fan_out!
    assert_equal :sent, push!(row(tsitsi, :mukando_confirm))
  end

  test "a turn swap and a keeper offer wait on the member asked" do
    group, sisters = mukando_group!
    keeper, tsitsi, rudo = sisters["Chipo"], sisters["Tsitsi"], sisters["Rudo"]
    start_cycle!(group, keeper, month: Date.new(2027, 1, 1))
    clear_enqueued_jobs

    swap = Mukando::AskSwap.call(group: group, user: rudo, with_member_id: mem(group, tsitsi).id)
    Mukando::OfferKeeper.call(group: group, user: keeper, member_id: mem(group, tsitsi).id)
    fan_out!
    assert_equal "Sisters circle: Rudo asked to swap payout turns with you", row(tsitsi, :mukando_swap_offered).text
    offer = row(tsitsi, :mukando_keeper_offered)
    assert_equal "Sisters circle: you were asked to keep the book", offer.text
    assert offer.needs_you?

    Mukando::AnswerSwap.call(swap: swap, user: tsitsi, answer: "declined")
    assert_not row(tsitsi, :mukando_swap_offered).needs_you?
    group.update!(keeper_offer: nil, keeper_offered_at: nil)
    assert_not Notification.find(offer.id).needs_you?
  end

  # ---- account and security ----

  test "a new API token is told by push and by email, whatever the person switched off" do
    device!(@kuda)
    @kuda.update!(quiet_hours_enabled: true, quiet_hours_start: "00:00", quiet_hours_end: "23:59")
    @household.memberships.find_by!(user: @kuda).update!(notifications_level: "none")
    token = Session.issue_token!(user: @kuda, name: "Agent")
    Notifications.publish(:api_token_created, subject: token)

    assert_emails 1 do
      perform_enqueued_jobs(only: [ Notifications::FanOutJob, ActionMailer::MailDeliveryJob ])
    end
    line = row(@kuda, :api_token_created)
    assert_nil line.household_id
    assert_equal "An API token was created for your account", line.text
    line.update!(seen_at: Time.current)
    assert_equal :sent, push!(line), "not held by quiet hours, a level, or having been seen"
    assert_equal "An API token was created", pushed.last["title"]

    mail = ActionMailer::Base.deliveries.last
    assert_equal [ @kuda.email_address ], mail.to
    assert_equal "An API token was created", mail.subject
    assert_match "revoke the token", mail.text_part.decoded
  end

  test "someone joining, leaving or taking over a household is told to its owners" do
    rudo = create_user("Rudo")
    membership = @household.memberships.create!(user: rudo, role: "member")
    fan_out!
    assert_equal "Rudo joined Moyo family", row(@kuda, :member_joined).text
    assert_empty rows(@tari, :member_joined), "owners only"
    assert_empty rows(rudo, :member_joined)

    Notifications.publish(:ownership_moved, subject: membership, household: @household, actor: @kuda, params: { at: "1" })
    membership.update!(role: "owner")
    fan_out!
    assert_equal "You are now the owner of Moyo family", row(rudo, :ownership_moved).text

    @household.memberships.find_by!(user: @tari).destroy!
    Notifications.publish(:member_removed, subject: @household, household: @household, actor: @kuda,
      params: { user_id: @tari.id, left: false, at: "2" })
    fan_out!
    assert_equal "Tari was removed from Moyo family", row(rudo, :member_removed).text
    assert_empty rows(@kuda, :member_removed), "Kuda did it"
  end

  test "a person who starts a household, or a pocket, is not a member joining" do
    assert_no_enqueued_jobs(only: Notifications::FanOutJob) do
      create_household(user: create_user("Nyasha"), name: "Nyasha's")
      Users::Pocket.find_or_create_for(@tari, like: @household)
    end
  end

  # ---- the coach and recaps ----

  test "the weekly check-in is told to the members who switched AI on, and says only that it is ready" do
    give_ai_consent!(@kuda)
    with_fake_llm(->(_tools, _question) { "Groceries is ahead of pace. Ease off this week." }) do
      Coach::WeeklyInsightJob.perform_now(@household.id)
    end
    fan_out!
    line = row(@kuda, :weekly_check_in)
    assert_equal "This week's check-in is ready", line.text
    assert_empty rows(@tari, :weekly_check_in), "Tari has not switched AI on"

    device!(@kuda)
    assert_equal :sent, push!(line)
    assert_no_match(/Groceries|pace/, pushed.last.to_json, "the coach's words stay in the app")
  end

  test "the mid-week heads-up is the coach's call: nothing when it says nothing, one a week when it speaks" do
    give_ai_consent!(@kuda)
    with_fake_llm(->(_tools, _question) { "NOTHING" }) { Coach::HeadsUpJob.perform_now(@household.id) }
    assert_equal 0, @household.insights.count
    assert_no_enqueued_jobs(only: Notifications::FanOutJob)

    chats = with_fake_llm(->(_tools, _question) { "Transport is nearly empty with three weeks to go. Move $20 from Groceries." }) do
      2.times { Coach::HeadsUpJob.perform_now(@household.id) }
    end
    assert_equal 1, chats.size, "at most one a week"
    insight = @household.insights.heads_up.sole
    fan_out!
    line = row(@kuda, :coach_heads_up)
    assert_equal insight, line.subject
    assert_equal "Your coach has a note for you", line.text

    insight.update!(dismissed_at: Time.current)
    assert_not Notification.find(line.id).visible?
  end

  test "the heads-up never runs for a household where nobody switched AI on" do
    chats = with_fake_llm(->(_tools, _question) { "Something." }) { Coach::HeadsUpJob.perform_now(@household.id) }
    assert_empty chats
    assert_equal 0, @household.insights.count
  end

  test "the evening slot asks the coach on Wednesday only" do
    wednesday = Date.new(2026, 12, 2)
    assert_enqueued_with(job: Coach::HeadsUpJob) { Notifications::Dates.household_evening(@household, wednesday) }
    assert_no_enqueued_jobs(only: Coach::HeadsUpJob) { Notifications::Dates.household_evening(@household, wednesday + 1) }
  end

  test "a month's recap is ready on the first morning of the next month" do
    Notifications::Dates.household_morning(@household, Date.new(2026, 12, 31))
    assert_no_enqueued_jobs(only: Notifications::FanOutJob)

    travel_to @household.zone.local(2027, 1, 1, 8)
    Notifications::Dates.household_morning(@household, Date.new(2027, 1, 1))
    fan_out!
    texts = rows(@kuda, :recap_ready).map(&:text)
    assert_includes texts, "Your December recap is ready"
    assert_includes texts, "Your 2026 recap is ready"
    month = rows(@kuda, :recap_ready).find { |line| line.params["period"] == "2026-12" }
    assert_equal Rails.application.routes.url_helpers.recap_path(month: "2026-12"), month.path
  end

  test "nothing recorded: told after a week and after three, then not again until something is recorded" do
    start = today
    told = lambda do |days|
      day = start + days
      travel_to @household.zone.local(day.year, day.month, day.day, 8)
      Notifications::Dates.household_morning(@household, day)
      fan_out!
      rows(@kuda, :nothing_recorded).size
    end
    assert_equal 0, told.(6)
    assert_equal 1, told.(7)
    assert_equal "Nothing recorded in Moyo family for 7 days", row(@kuda, :nothing_recorded).text
    assert_equal 1, told.(9)
    assert_equal 1, told.(15)
    assert_equal 2, told.(21)
    assert_equal 2, told.(40), "then silence"

    spend!(@household, @groceries, 500, user: @tari)
    assert_not row(@kuda, :nothing_recorded).still_true?
  end

  test "the hourly scheduler picks the households and groups whose clock says 8 or 18" do
    group, sisters = mukando_group!
    start_cycle!(group, sisters["Chipo"])
    clear_enqueued_jobs
    at = @household.zone.local(2026, 12, 2, 8, 5)

    Notifications::DatesSchedulerJob.perform_now(at)
    jobs = enqueued_jobs.select { |job| job["job_class"] == "Notifications::DatesJob" }.map { |job| job["arguments"] }
    assert_includes jobs, [ "household", @household.id, "2026-12-02", "morning" ]
    assert_includes jobs, [ "group", group.id, "2026-12-02", "morning" ]

    clear_enqueued_jobs
    Notifications::DatesSchedulerJob.perform_now(at + 1.hour)
    assert_no_enqueued_jobs(only: Notifications::DatesJob)
    Notifications::DatesSchedulerJob.perform_now(at + 10.hours)
    assert_equal [ [ "household", @household.id, "2026-12-02", "evening" ] ],
      enqueued_jobs.select { |job| job["job_class"] == "Notifications::DatesJob" }.map { |job| job["arguments"] }.select { |args| args[1] == @household.id && args[0] == "household" }
  end

  # ---- the email for something that waited a day ----

  test "a loan request that waits a day is emailed once, only when no phone could be told" do
    loan = Loans::Request.call(household: @household, user: @tari, kind: "personal", principal_cents: 10_000, months: 2)
    assert_enqueued_with(job: Notifications::FallbackJob) { fan_out! }
    line = row(@kuda, :loan_requested)
    assert Notifications::FallbackJob.send?(line)

    assert_emails 1 do
      Notifications::FallbackJob.perform_now(line.id)
      perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob)
    end
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ @kuda.email_address ], mail.to
    assert_equal "Waiting for you in Dura: A loan request needs you", mail.subject
    assert_match "Tari asked to borrow from the piggy", mail.text_part.decoded
    assert_match %r{/notifications/#{line.id}/open}, mail.text_part.decoded
    assert mail["List-Unsubscribe"].value.include?("/notifications/unsubscribe?token=")

    device!(@kuda)
    assert_not Notifications::FallbackJob.send?(Notification.find(line.id)), "a phone can be told"
    @kuda.web_push_subscriptions.delete_all
    NotificationPreference.create!(user: @kuda, category: "needs_you", email: false)
    @kuda.notification_preferences.reset
    assert_not Notifications::FallbackJob.send?(Notification.find(line.id)), "switched off"
    @kuda.notification_preferences.delete_all
    @kuda.notification_preferences.reset
    Loans::Decline.call(loan: loan, user: @kuda)
    assert_not Notifications::FallbackJob.send?(Notification.find(line.id)), "no longer waiting"
  end

  # ---- kinds that have gone ----

  test "a line whose kind this release no longer knows is not shown, counted or pushed" do
    Notification.create!(user: @kuda, household: @household, kind: "retired_kind", key: "retired:1", bumped_at: Time.current)
    gone = @kuda.notifications.sole
    assert_not gone.visible?
    assert_not gone.needs_you?
    assert_not Notifications.badge(@kuda).any?
    assert_equal :gone, push!(gone)
  end

  test "every kind names its category, and only security kinds are mandatory" do
    Notifications.kinds.each_value do |kind|
      known = Notifications::CATEGORIES.key?(kind.category) || kind.category == "security"
      assert known, "#{kind.key} has category #{kind.category.inspect}"
      assert_equal kind.category == "security", kind.mandatory, kind.key
      assert_nil kind.email, "#{kind.key}: a savings group never emails" if kind.scope == :group
    end
  end
end
