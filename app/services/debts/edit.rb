module Debts
  # Change a debt's details: name, kind, lender, rate, minimum, due day, note.
  # The balance is not one of them: a new figure from a statement is
  # Debts::CorrectBalance, so the history keeps it.
  class Edit < Base
    FIELDS = %i[name kind lender rate rate_bps minimum_payment minimum_payment_cents due_day note].freeze

    def initialize(debt:, user:, attributes:)
      super(debt:, user:)
      @attributes = attributes.to_h.symbolize_keys.slice(*FIELDS)
    end

    private
      def perform
        member!
        debt.update!(@attributes)
        debt
      end
  end
end
