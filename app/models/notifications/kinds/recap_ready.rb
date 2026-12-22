module Notifications
  module Kinds
    # A month (or a year) has closed and its recap can be opened. The recap
    # is worked out when it is opened: the row keeps only which period.
    class RecapReady < Kind
      self.key = "recap_ready"
      self.category = "coach"
      self.wait = 20.seconds
      self.ttl = 2.days
      self.toast = false

      def self.dedup_key(subject, params = {}) = "#{key}:#{subject.id}:#{params["period"]}"

      def icon = "chart-bar"
      def visible? = subject.present? && period.present?
      def text = "Your #{label} recap is ready"
      def path = year? ? routes.recap_path(year: period) : routes.recap_path(month: period)
      def push_title = "Your #{label} recap is ready"
      def push_body(amounts:) = "See how #{household.name} did."

      private
        def period = params["period"].to_s
        def year? = period.match?(/\A\d{4}\z/)
        def label = year? ? period : Date.strptime(period, "%Y-%m").strftime("%B")
    end
  end
end
