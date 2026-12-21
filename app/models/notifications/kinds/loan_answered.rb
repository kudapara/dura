module Notifications
  module Kinds
    # The answer to a loan request, for the member who asked.
    class LoanAnswered < Kind
      self.key = "loan_answered"
      self.category = "needs_you"
      self.wait = 20.seconds
      self.ttl = 2.days

      def self.recipients(subject:, household:, actor:)
        super.select { |user| user.id == subject.requested_by_id }
      end

      def icon = "hand-coins"
      def visible? = subject.present? && !subject.pending? && subject.status != "cancelled"
      def text = subject.status == "declined" ? "#{who} declined your loan request" : "#{who} approved your loan"
      def detail = money(subject.principal_cents)
      def path = routes.loan_path(subject)
      def push_title = subject.status == "declined" ? "Your loan request was declined" : "Your loan was approved"
      def push_body(amounts:) = amounts ? "#{detail} from the piggy in #{household.name}" : "From the piggy in #{household.name}"
    end
  end
end
