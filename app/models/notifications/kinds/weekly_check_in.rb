module Notifications
  module Kinds
    # Monday's check-in from the coach is on the table. The coach's words are
    # shown only in the app: the push says that it is ready and no more.
    # Only members who switched AI on are told.
    class WeeklyCheckIn < Kind
      self.key = "weekly_check_in"
      self.category = "coach"
      self.wait = 20.seconds
      self.ttl = 1.day
      self.toast = false

      def self.recipients(subject:, household:, actor:) = super.select(&:ai_consent?)

      def icon = "sparkle"
      def visible? = subject.present? && subject.dismissed_at.nil?
      def text = "This week's check-in is ready"
      def push_title = "Your weekly check-in is ready"
      def push_body(amounts:) = "The coach looked at #{household.name}'s month so far."
    end
  end
end
