module Notifications
  module Kinds
    # A piggy loan payment passed its day unpaid: the household is told once
    # for that payment, the morning after.
    class LoanInstalmentMissed < Kind
      self.key = "loan_instalment_missed"
      self.category = "dates"
      self.wait = 20.seconds
      self.ttl = 1.day
      self.toast = false

      def self.dedup_key(subject, params = {}) = "#{key}:#{subject.id}:#{params["due_on"]}"

      def icon = "hand-coins"
      def visible? = subject.present? && subject.active?
      def still_true? = visible? && subject.open? && subject.behind?(household.today)

      def text
        return "The piggy loan is back on track" unless subject.open? && subject.behind?(household.today)
        mine? ? "Your piggy loan payment is overdue" : "#{subject.borrower_name}'s piggy loan payment is overdue"
      end

      def detail = (money(subject.schedule.due_cents(household.today)) if subject.open?)
      def path = routes.loan_path(subject)
      def push_title = mine? ? "Your piggy loan payment is overdue" : "A piggy loan payment is overdue"
      def push_body(amounts:) = amounts ? "#{detail} is owed to the piggy in #{household.name}" : "Owed to the piggy in #{household.name}"

      private
        def mine? = subject.personal? && subject.borrower_id == user.id
    end
  end
end
