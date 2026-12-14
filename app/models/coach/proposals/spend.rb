module Coach
  module Proposals
    # "I spent 12 on bread from groceries" -> Ledger::RecordSpend.
    class Spend < Base
      OLDEST_DAYS = 60

      tool_description "Draft recording a spend the person tells you about. Nothing is recorded until they confirm the card."
      tool_param :envelope, description: "Name of the envelope the spend counts against", required: true
      tool_param :amount, type: :number, description: "Amount in the household currency", required: true
      tool_param :note, description: "What it was for, in a few words", required: false
      tool_param :paid_from, description: "Only when the cash came out of a different envelope: that envelope's name (this creates an IOU)", required: false
      tool_param :date, description: "YYYY-MM-DD, only when it was not today", required: false

      attribute :budget_envelope_id, :integer
      attribute :cash_envelope_id, :integer
      attribute :amount_cents, :integer
      attribute :note, :string
      attribute :occurred_on, :date

      validate { check_envelope(:budget_envelope_id, "The envelope", spendable: true) }
      validate { check_envelope(:cash_envelope_id, "The envelope paying", spendable: true) }
      validate { check_amount(:amount_cents) }
      validates :note, length: { maximum: NOTE_LIMIT }
      validate :date_in_range

      def self.from_tool(args, household:, user:)
        lookup = Lookup.new(household)
        budget, error = lookup.envelope!(args[:envelope], spendable: true)
        return error if error
        cash = budget
        if args[:paid_from].present?
          cash, error = lookup.envelope!(args[:paid_from], spendable: true)
          return error if error
        end
        date, error = date_from(args[:date])
        return error if error

        new(household: household, user: user, budget_envelope_id: budget.id, cash_envelope_id: cash.id,
          amount_cents: cents_from(args[:amount]), note: args[:note].to_s.squish.presence, occurred_on: date)
      end

      def summary
        text = "Record a #{money(amount_cents)} spend from #{envelope_label(budget)}"
        text += ", paid with #{envelope_label(cash)} cash" if borrowed?
        text += " on #{date(occurred_on)}" if occurred_on && occurred_on != household.today
        text += ": #{note}" if note.present?
        text
      end

      def detail
        "#{cash.name} cash #{money(cash.balance_cents)} → #{money(cash.balance_cents - amount_cents)}" +
          (borrowed? ? ". #{cash.name} lends #{budget.name} #{money(amount_cents)}." : "")
      end

      def apply!
        entry = Ledger::RecordSpend.call(household: household, user: user, budget_envelope_id: budget_envelope_id,
          cash_envelope_id: cash_envelope_id, amount_cents: amount_cents, note: note, occurred_at: occurred_at)
        { "text" => "Recorded #{money(amount_cents)} from #{budget.name}#{": #{note}" if note.present?}.", "entry_id" => entry.id }
      end

      private
        def budget = @budget ||= find_envelope(budget_envelope_id, spendable: true)
        def cash = @cash ||= find_envelope(cash_envelope_id, spendable: true)
        def borrowed? = cash_envelope_id != budget_envelope_id

        def occurred_at
          return nil if occurred_on.nil? || occurred_on == household.today
          household.zone.local(occurred_on.year, occurred_on.month, occurred_on.day, 12)
        end

        def date_in_range
          return if occurred_on.nil?
          errors.add(:base, "A spend can't be in the future.") if occurred_on > household.today
          errors.add(:base, "That date is more than #{OLDEST_DAYS} days ago: record it from the envelope.") if occurred_on < household.today - OLDEST_DAYS
        end
    end
  end
end
