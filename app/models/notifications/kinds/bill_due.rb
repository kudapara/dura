module Notifications
  module Kinds
    # A bill that is due and still unpaid. The nudges themselves (email and
    # push, the person's own time of day, Paid and Snooze) belong to
    # BillReminders::Deliver; this is the same nudge in the inbox, where it
    # waits under "Needs you" until the bill is paid or skipped.
    class BillDue < Kind
      self.key = "bill_due"
      self.category = "dates"
      self.actionable = true
      self.toast = false

      def self.dedup_key(subject, _params = {}) = "bill_due:#{subject.id}"

      def icon = "calendar-check"
      def visible? = subject.present? && subject.bill.present? && !subject.bill.archived?
      def still_true? = visible? && subject.open?
      def resolved? = !subject.open?

      def text = "#{due_line}#{" and the envelope is short" if subject.short?}"

      def due_line
        days = (subject.due_on - household.today).to_i
        return "#{subject.bill.name} was #{subject.skipped? ? "skipped" : "paid"}" unless subject.open?
        case days
        when 0 then "#{subject.bill.name} is due today"
        when 1 then "#{subject.bill.name} is due tomorrow"
        when 2.. then "#{subject.bill.name} is due in #{days} days"
        else "#{subject.bill.name} was due #{subject.due_on.strftime("%-d %b")}"
        end
      end

      def detail = (money(subject.remaining_cents, subject.bill.envelope.currency_code) if subject.open?)
      def path = routes.pay_bill_occurrence_path(subject.bill, subject)
      def push_title = text
      def push_body(amounts:) = amounts ? "#{detail} still due" : nil
    end
  end
end
