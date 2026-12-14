module Debts
  # Log a payment made on a debt: the balance comes down by the amount and the
  # history keeps it. Paying the whole balance marks the debt paid off.
  #
  # A record of what was paid, not money moving: no envelope changes, unless
  # record_spend_from is an envelope id, in which case the same payment is
  # ALSO recorded as an ordinary spend from that envelope (Ledger::RecordSpend,
  # in the same transaction) and linked from the history. Undoing that spend
  # later undoes the spend only; the debt's balance is the household's record
  # and is corrected the usual way.
  class Pay < Base
    def initialize(debt:, user:, amount_cents:, note: nil, record_spend_from: nil)
      super(debt:, user:)
      @amount_cents, @note, @record_spend_from = amount_cents, note, record_spend_from.presence
    end

    private
      def perform
        member!
        active!
        unless @amount_cents.is_a?(Integer) && @amount_cents.positive?
          raise Ledger::Error, "Amount must be more than zero."
        end
        if @amount_cents > debt.balance_cents
          raise Ledger::Error, "That's more than the #{fmt(debt.balance_cents)} owed. Correct the balance first if it changed."
        end

        entry = if @record_spend_from
          Ledger::RecordSpend.call(household: household, user: user, budget_envelope_id: @record_spend_from,
            amount_cents: @amount_cents, note: @note.presence || "Debt payment: #{debt.name}")
        end

        debt.update!(balance_cents: debt.balance_cents - @amount_cents)
        event = event!("payment", amount_cents: @amount_cents, entry: entry, note: @note.presence)
        close_as!("paid_off") if debt.balance_cents.zero?
        event
      end
  end
end
