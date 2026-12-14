module Bills
  # Pay a bill occurrence by recording a normal spend from the bill's envelope
  # (Ledger::RecordSpend), linked to the occurrence. Part payments are allowed.
  # No balance changes until this runs: a bill is only a plan.
  class Pay
    attr_reader :household, :user

    def self.call(...) = new(...).call

    def initialize(household:, user:, occurrence_id:, amount_cents: nil, note: nil)
      @household = household
      @user = user
      @occurrence_id = occurrence_id
      @amount_cents = amount_cents
      @note = note
    end

    def call
      ApplicationRecord.transaction do
        # Lock the occurrence first: two payments read the same remaining
        # amount, and without the row lock both pass the check and overpay it.
        occurrence = household.bill_occurrences.includes(:bill).lock.find(@occurrence_id)
        bill = occurrence.bill
        remaining = occurrence.remaining_cents
        raise Ledger::Error, "This bill is already paid." if remaining.zero?

        amount = @amount_cents || remaining
        unless amount.is_a?(Integer) && amount.positive?
          raise Ledger::Error, "Amount must be more than zero."
        end
        if amount > remaining
          raise Ledger::Error, "That's more than the #{bill.format_money(remaining)} still due on this bill."
        end
        if bill.envelope.currency_code != bill.currency_code
          raise Ledger::Error, "#{bill.name} is due in #{bill.household.currency_for(bill.currency_code).name} but " \
            "#{bill.envelope.name} holds #{bill.envelope.currency.name}. Change the money first, then pay."
        end

        entry = Ledger::RecordSpend.call(household: household, user: user, budget_envelope_id: bill.envelope_id,
          amount_cents: amount, note: @note.presence || "Bill: #{bill.name}")
        BillPayment.create!(household: household, bill_occurrence: occurrence, entry: entry, amount_cents: amount)
        entry
      end
    end
  end
end
