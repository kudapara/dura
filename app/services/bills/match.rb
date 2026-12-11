module Bills
  # Match a spend that was already recorded to a bill occurrence, after the
  # fact. Nothing moves: the entry keeps its money, this only links it.
  #
  # The spend must come out of the bill's own envelope (its budget envelope),
  # so a bill never claims money from another envelope's plan. amount_cents
  # defaults to as much as the spend and the occurrence can both take.
  class Match
    attr_reader :household, :user

    def self.call(...) = new(...).call

    def initialize(household:, user:, occurrence_id:, entry_id:, amount_cents: nil)
      @household = household
      @user = user
      @occurrence_id = occurrence_id
      @entry_id = entry_id
      @amount_cents = amount_cents
    end

    def call
      ApplicationRecord.transaction do
        # Same row lock as Bills::Pay: the remaining amount must not move
        # between the check and the payment row.
        occurrence = household.bill_occurrences.includes(:bill).lock.find(@occurrence_id)
        raise Ledger::Error, "This bill is already paid." if occurrence.remaining_cents.zero?

        entry = household.entries.live.includes(:spend, :postings).find(@entry_id)
        spend = entry.spend or raise Ledger::Error, "Only a spend can pay a bill."
        bill = occurrence.bill
        if spend.budget_envelope_id != bill.envelope_id
          raise Ledger::Error, "That spend came out of #{spend.budget_envelope.name}, but this bill is paid from #{bill.envelope.name}."
        end
        if BillPayment.exists?(bill_occurrence_id: occurrence.id, entry_id: entry.id)
          raise Ledger::Error, "That spend is already matched to this bill."
        end

        amount = @amount_cents || [ spend.amount_cents, occurrence.remaining_cents ].min
        unless amount.is_a?(Integer) && amount.positive?
          raise Ledger::Error, "Amount must be more than zero."
        end
        if amount > spend.amount_cents
          raise Ledger::Error, "That spend was only #{household.format_money(spend.amount_cents)}."
        end
        if amount > occurrence.remaining_cents
          raise Ledger::Error, "That's more than the #{household.format_money(occurrence.remaining_cents)} still due on this bill."
        end

        BillPayment.create!(household: household, bill_occurrence: occurrence, entry: entry, amount_cents: amount)
      end
    end
  end
end
