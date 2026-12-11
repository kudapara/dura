module BillReminders
  # One household, one person, one day: work out today's nudges and send them.
  # Enqueued by BillReminderSchedulerJob; safe to run twice (BillReminders::
  # Deliver claims each nudge first).
  class SendJob < ApplicationJob
    queue_as :default
    discard_on ActiveRecord::RecordNotFound

    def perform(household_id, user_id, on = nil)
      household = Household.find(household_id)
      return if household.demo?

      membership = household.memberships.includes(:user).find_by(user_id: user_id)
      return unless membership

      user = membership.user
      return if user.disabled? || !user.bill_reminders_subscribed?

      nudges = BillReminders::Schedule.due_for(household, user, on: on ? Date.iso8601(on.to_s) : household.today)
      BillReminders::Deliver.call(household: household, user: user, nudges: nudges)
    end
  end
end
