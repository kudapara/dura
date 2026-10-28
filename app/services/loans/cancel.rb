module Loans
  # R34: the requester can cancel while the request is pending.
  class Cancel < Base
    private
      def perform
        pending!
        raise Ledger::Error, "Only #{loan.requested_by.display_name} can cancel this request." if user.id != loan.requested_by_id
        loan.update!(status: "cancelled", cancelled_at: Time.current)
        event!("cancelled")
        loan
      end
  end
end
