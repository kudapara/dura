module Debts
  # A new balance from a statement (interest added, a fee, a payment that
  # wasn't logged). The history keeps the old and new figures. A balance of
  # zero marks the debt paid off.
  class CorrectBalance < Base
    def initialize(debt:, user:, balance_cents:, note: nil)
      super(debt:, user:)
      @balance_cents, @note = balance_cents, note
    end

    private
      def perform
        member!
        active!
        unless @balance_cents.is_a?(Integer) && @balance_cents >= 0
          raise Ledger::Error, "The balance must be an amount, zero or more."
        end
        raise Ledger::Error, "That's already the balance." if @balance_cents == debt.balance_cents

        before = debt.balance_cents
        debt.update!(balance_cents: @balance_cents)
        event = event!("corrected", amount_cents: @balance_cents - before, note: @note.presence)
        close_as!("paid_off") if debt.balance_cents.zero?
        event
      end
  end
end
