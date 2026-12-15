require "test_helper"

# Reminders go to the members responsible for a bill by default; a bill shared
# by everyone still nudges everyone, Membership#bill_reminder_scope "all" asks
# for every bill, and the person's own settings (opt-out, timing) still rule.
# The calendar feed can be limited to "my bills" the same way.
class BillRemindersTargetingTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    travel_to Time.zone.local(2026, 12, 2, 8)
    @alex = create_user("Alex")
    @household = create_household(user: @alex, name: "Moyo family")
    @sam = create_user("Sam")
    @household.memberships.create!(user: @sam, role: "member")
    @groceries = env(@household, "Groceries")
    add("Rent", nil)                                          # everyone's
    add("Phone", { split: "equal", user_ids: [ @sam.id ] })  # Sam's
    add("Gym", { split: "custom", shares: { @alex.id => 3_000 } })
  end

  teardown { travel_back }

  def add(name, responsibility)
    Bills::Create.call(household: @household, user: @alex, responsibility: responsibility,
      attributes: { name: name, amount_cents: 3_000, due_on: Date.new(2026, 12, 5), repeat: "monthly", envelope_id: @groceries.id })
  end

  def nudged(user) = BillReminders::Schedule.due_for(@household, user).map { it.occurrence.bill.name }.sort

  test "each person is nudged for their own bills and everyone's" do
    assert_equal %w[Gym Rent], nudged(@alex)
    assert_equal %w[Phone Rent], nudged(@sam)
  end

  test "scope all brings back every bill, for that household only" do
    @household.memberships.find_by!(user: @alex).update!(bill_reminder_scope: "all")
    assert_equal %w[Gym Phone Rent], nudged(@alex)
    assert_equal %w[Phone Rent], nudged(@sam)
  end

  test "the person's own settings still apply: an opt-out sends nothing" do
    @sam.unsubscribe_from_bill_reminders!
    assert_no_enqueued_emails do
      BillReminders::Deliver.call(household: @household, user: @sam, nudges: BillReminders::Schedule.due_for(@household, @sam))
    end
    assert_equal 0, BillReminder.count

    assert_enqueued_emails 1 do
      BillReminders::Deliver.call(household: @household, user: @alex, nudges: BillReminders::Schedule.due_for(@household, @alex))
    end
    assert_equal %w[Gym Rent], BillReminder.where(user: @alex).map { it.bill_occurrence.bill.name }.sort
  end

  test "the calendar feed shows every bill by default and only mine when asked" do
    membership = @household.memberships.find_by!(user: @sam)
    summaries = -> { Calendars::Feed.new(membership.reload).occurrences.map { it.bill.name }.uniq.sort }
    assert_equal %w[Gym Phone Rent], summaries.()
    membership.update!(calendar_scope: "mine")
    assert_equal %w[Phone Rent], summaries.()
  end
end
