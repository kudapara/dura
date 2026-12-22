module Notifications
  module Kinds
    # A piggy loan payment falls due today: whoever repays it is told (the
    # borrower of a personal loan, every member for a household one), and it
    # waits under "Needs you" until that payment is settled.
    class LoanInstalmentDue < Kind
      self.key = "loan_instalment_due"
      self.category = "dates"
      self.actionable = true
      self.wait = 20.seconds
      self.ttl = 1.day
      self.toast = false
      self.email = :fallback

      class << self
        def dedup_key(subject, params = {}) = "#{key}:#{subject.id}:#{params["due_on"]}"

        def recipients(subject:, household:, actor:)
          subject.personal? ? super.select { |user| user.id == subject.borrower_id } : super
        end
      end

      def icon = "hand-coins"
      def visible? = subject.present? && subject.active?
      def still_true? = visible? && subject.open? && owed.positive?
      def resolved? = !subject.open? || owed.zero?
      def text = resolved? ? "The piggy loan payment was made" : "A piggy loan payment is due#{" today" if due_on == household.today}"
      def detail = (money(owed) if owed.positive?)
      def path = routes.loan_path(subject)
      def push_title = "A piggy loan payment is due today"
      def push_body(amounts:) = amounts ? "#{detail} to the piggy in #{household.name}" : "To the piggy in #{household.name}"

      private
        def due_on = Date.iso8601(params["due_on"].to_s)

        # What is still unsettled on payments due up to that day.
        def owed
          @owed ||= subject.open? ? subject.schedule.rows.select { |row| row.due_on <= due_on }.sum(&:outstanding_cents) : 0
        end
    end
  end
end
