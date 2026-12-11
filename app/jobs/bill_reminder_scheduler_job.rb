# Every few minutes, find the people whose reminder time has just come round
# in their household's zone and ask for their household's nudges. The exact
# minute is theirs (users.bill_reminder_at); the zone is the household's.
#
# Idempotent by construction: a second tick in the same window enqueues the
# same work, and BillReminders::Deliver's claim rows drop the duplicates.
class BillReminderSchedulerJob < ApplicationJob
  queue_as :default
  WINDOW = 5.minutes

  def perform(now = Time.current)
    Household.real.find_each do |household|
      next if household.demo?

      local = now.in_time_zone(household.zone)
      household.memberships.includes(:user).find_each do |membership|
        user = membership.user
        next if user.disabled? || !user.bill_reminders_subscribed?
        next unless due_now?(user, local)

        BillReminders::SendJob.perform_later(household.id, user.id, local.to_date.iso8601)
      end
    end
  end

  private
    # The tick that lands in [at, at + 5 minutes) is the one. A coarse tick
    # still hits the window exactly once per hour, and the claim rows make a
    # repeated tick harmless.
    def due_now?(user, local)
      start = local.change(hour: user.reminder_hour, min: user.reminder_minute)
      local >= start && local < start + WINDOW
    end
end
