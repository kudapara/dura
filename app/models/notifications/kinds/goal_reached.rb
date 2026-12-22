module Notifications
  module Kinds
    # An envelope's savings goal reached 100%. Earlier milestones are a toast
    # on the table and nothing more.
    class GoalReached < Kind
      self.key = "goal_reached"
      self.category = "money"
      self.ttl = 1.day
      # The table already celebrates it for whoever is looking.
      self.toast = false

      def icon = "piggy-bank"
      def visible? = subject.present? && subject.envelope.present? && !subject.envelope.archived_at?
      def text = "Goal reached: #{goal_name}"
      def detail = money(subject.goal_cents, subject.envelope.currency_code)
      def path = routes.envelope_path(subject.envelope)
      def push_title = "A savings goal was reached"
      def push_body(amounts:) = amounts ? "#{subject.envelope.label} reached #{detail} in #{household.name}." : "#{subject.envelope.label} is full in #{household.name}."

      private
        def goal_name = subject.envelope.goal_name.presence || subject.envelope.label
    end
  end
end
