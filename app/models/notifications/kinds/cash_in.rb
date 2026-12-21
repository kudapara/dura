module Notifications
  module Kinds
    # Another member cashed in and stuffed the envelopes.
    class CashIn < Kind
      self.key = "cash_in"
      self.category = "money"
      self.capped = true

      def icon = "coins"
      def visible? = subject.present? && !subject.voided? && subject.cash_in.present?
      def text = "#{who} cashed in and stuffed the envelopes"
      def detail = money(subject.cash_in.cash_cents, subject.cash_in.currency_code)
      def path = routes.entry_path(subject)
      def push_title = "Cash came in"
      def push_body(amounts:) = amounts ? "#{who} cashed in #{detail} in #{household.name}" : "#{who} cashed in and stuffed the envelopes"
    end
  end
end
