module Notifications
  module Kinds
    # A receipt the person sent has been read (or could not be), and waits
    # for them to check it. The merchant's name stays in the app: a push says
    # only that a receipt is ready.
    class ReceiptRead < Kind
      self.key = "receipt_read"
      self.category = "needs_you"
      self.actionable = true
      self.wait = 20.seconds
      self.ttl = 1.day

      def self.recipients(subject:, household:, actor:)
        super.select { |user| user.id == subject.user_id }
      end

      def icon = "receipt"
      def visible? = subject.present? && !subject.discarded? && !subject.reading?
      def still_true? = visible? && subject.open?
      def resolved? = !subject.open?
      def text = subject.failed? ? "A receipt couldn't be read" : "#{subject.title} is ready to check"
      def detail = (money(subject.items_total_cents) if subject.ready? && subject.items.any?)
      def path = routes.receipt_scan_path(subject)
      def push_title = subject.failed? ? "A receipt couldn't be read" : "Your receipt is ready to check"
      def push_body(amounts:) = subject.failed? ? "Open Dura to try again or type it in." : "Nothing is deducted until you confirm."
    end
  end
end
