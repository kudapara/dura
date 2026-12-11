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
      occurrence = household.bill_occurrences.includes(:bill).find(@occurrence_id)
      bill = occurrence.bill
      raise Ledger::Error, "This bill is already paid." if occurrence.remaining_cents.zero?

      amount = @amount_cents || occurrence.remaining_cents
      unless amount.is_a?(Integer) && amount.positive?
        raise Ledger::Error, "Amount must be more than zero."
      end
      if amount > occurrence.remaining_cents
        raise Ledger::Error, "That's more than the #{household.format_money(occurrence.remaining_cents)} still due on this bill."
      end

      ApplicationRecord.transaction do
        entry = Ledger::RecordSpend.call(household: household, user: user, budget_envelope_id: bill.envelope_id,
          amount_cents: amount, note: @note.presence || "Bill: #{bill.name}")
        BillPayment.create!(household: household, bill_occurrence: occurrence, entry: entry, amount_cents: amount)
        entry
      end
    end
  end
end
