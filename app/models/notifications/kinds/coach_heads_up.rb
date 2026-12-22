module Notifications
  module Kinds
    # A mid-week note the coach judged worth interrupting for (at most one a
    # week, Coach::HeadsUpJob). What it says is shown only in the app.
    class CoachHeadsUp < Kind
      self.key = "coach_heads_up"
      self.category = "coach"
      self.wait = 20.seconds
      self.ttl = 1.day
      self.toast = false

      def self.recipients(subject:, household:, actor:) = super.select(&:ai_consent?)

      def icon = "sparkle"
      def visible? = subject.present? && subject.dismissed_at.nil?
      def text = "Your coach has a note for you"
      def push_title = "Your coach has a note"
      def push_body(amounts:) = "Something in #{household.name} is worth a look before the week ends."
    end
  end
end
