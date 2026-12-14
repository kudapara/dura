module Coach
  module Proposals
    # "Remind me about rent two days before" -> the person's own bill reminder
    # setting. Reminders are per person and cover every bill, so the card says
    # so rather than pretending to be about one bill.
    class ReminderTiming < Base
      DAYS = 1..14

      tool_description "Draft the person's bill reminder timing: how many days before a due date their first reminder comes (1 to 14). It covers all their bills, plus the day before and the day itself. Nothing changes until they confirm the card."
      tool_param :days_before, type: :integer, description: "Days before the due date, 1 to 14", required: true

      attribute :days_before, :integer

      validate { errors.add(:base, "Reminders can come 1 to 14 days before.") unless DAYS.cover?(days_before) }
      validate { errors.add(:base, "Only the person asking can change their reminders.") if user.nil? }

      def self.from_tool(args, household:, user:)
        return "Only the person asking can change their reminders." unless user
        new(household: household, user: user, days_before: args[:days_before].to_s[/\A\s*\d+/]&.to_i)
      end

      def summary = "Remind you about every bill #{days(days_before)} before, the day before and on the day"

      def detail
        return "Bill reminders are off for you now: this turns them on" unless user.bill_reminders_subscribed?
        "Now #{days(user.bill_reminder_days_before)} before"
      end

      def apply!
        user.update!(bill_reminder_days_before: days_before, bill_reminder_opted_out_at: nil)
        { "text" => "Bill reminders: #{days(days_before)} before, the day before and on the day.",
          "path" => Rails.application.routes.url_helpers.settings_section_path("notifications", anchor: "bill-reminders") }
      end

      private
        def days(n) = "#{n} day#{"s" unless n == 1}"
    end
  end
end
