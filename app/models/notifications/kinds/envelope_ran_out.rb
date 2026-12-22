module Notifications
  module Kinds
    # A spend emptied an envelope, or an envelope started spending another's
    # cash. Told once per envelope per month, to everyone but the person who
    # recorded it.
    class EnvelopeRanOut < Kind
      self.key = "envelope_ran_out"
      self.category = "money"
      self.ttl = 12.hours

      def self.dedup_key(subject, params = {}) = "#{key}:#{subject.id}:#{params["month"]}"

      def icon = "wallet"
      def visible? = subject.present? && !subject.archived_at?
      def still_true? = visible? && (lender ? true : !subject.balance_cents.positive?)
      def text = lender ? "#{subject.label} is borrowing from #{lender.label}" : "#{subject.label} has run out"
      def path = routes.envelope_path(subject)
      def push_title = lender ? "#{subject.label} is borrowing" : "#{subject.label} has run out"
      def push_body(amounts:) = lender ? "It is spending cash from #{lender.label} in #{household.name}." : "Nothing is left in it this month in #{household.name}."

      private
        def lender = @lender ||= (household.envelopes.find_by(id: params["lender_id"]) if params["lender_id"])
    end
  end
end
