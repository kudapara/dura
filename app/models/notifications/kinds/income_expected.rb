module Notifications
  module Kinds
    # The day income was expected, that evening, if no cash-in has been
    # matched to it. It waits under "Needs you" until the money is cashed in.
    # The income's name is something a person typed, so it stays in the app.
    class IncomeExpected < Kind
      self.key = "income_expected"
      self.category = "dates"
      self.actionable = true
      self.wait = 20.seconds
      self.ttl = 1.day
      self.toast = false

      def icon = "coins"
      def visible? = subject.present? && subject.expected_income.present? && !subject.expected_income.archived_at?
      def still_true? = visible? && subject.open?
      def resolved? = !subject.open?
      def text = subject.open? ? "Did #{subject.expected_income.name} arrive?" : "#{subject.expected_income.name} arrived"
      def detail = money(subject.amount_cents, subject.expected_income.currency_code)
      def path = routes.expected_income_path(subject.expected_income)
      def push_title = "Did your income arrive?"
      def push_body(amounts:) = amounts ? "#{detail} was expected today in #{household.name}. Cash it in when it lands." : "It was expected today in #{household.name}. Cash it in when it lands."
    end
  end
end
