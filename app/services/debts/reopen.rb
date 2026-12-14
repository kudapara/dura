module Debts
  # Bring a paid-off or archived debt back into the plan (a balance that came
  # back, or an archive by mistake). Its balance stays what it was; correct it
  # if it changed.
  class Reopen < Base
    private
      def perform
        member!
        raise Ledger::Error, "This debt is already in the plan." if debt.active?
        debt.update!(status: "active", closed_at: nil)
        event!("reopened")
        debt
      end
  end
end
