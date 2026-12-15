module Debts
  # Mark a debt paid off (its balance goes to zero, kept in the history) or
  # archive it (it leaves the plan as it is, say a debt someone forgave or one
  # added by mistake). Reopen brings either back into the plan.
  class Close < Base
    def initialize(debt:, user:, as:)
      super(debt:, user:)
      @as = as.to_s
    end

    private
      def perform
        member!
        active!
        case @as
        when "paid_off"
          if (before = debt.balance_cents).positive?
            debt.update!(balance_cents: 0)
            event!("corrected", amount_cents: -before, note: "Marked paid off")
          end
          close_as!("paid_off")
        when "archived"
          close_as!("archived")
        else
          raise Ledger::Error, "A debt can be marked paid off or archived."
        end
        debt
      end
  end
end
