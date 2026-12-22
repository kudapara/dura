module Notifications
  module Kinds
    # A member asked to borrow from the piggy: everyone who can approve is
    # told, and it waits under "Needs you" until someone answers.
    class LoanRequested < Kind
      self.key = "loan_requested"
      self.category = "needs_you"
      self.actionable = true
      self.wait = 20.seconds
      self.ttl = 2.days
      self.email = :fallback

      def self.recipients(subject:, household:, actor:)
        super.select { |user| subject.approver?(user) }
      end

      def icon = "hand-coins"
      def still_true? = visible? && subject.pending?
      def resolved? = !subject.pending?
      def text = "#{requester} asked to borrow from the piggy"
      def detail = money(subject.principal_cents)
      def path = routes.loan_path(subject)
      def push_title = "A loan request needs you"
      def push_body(amounts:) = amounts ? "#{requester} asked to borrow #{detail} from the piggy" : "#{requester} asked to borrow from the piggy"

      private
        def requester = subject.requested_by.display_name
    end
  end
end
