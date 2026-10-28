module Loans
  # R11 / D4: a member other than the borrower forgives any part of what is
  # left. No cash moves; the forgiven amount comes off the end of the plan.
  # Forgiving the rest closes the loan.
  class Forgive < Base
    def initialize(loan:, user:, amount_cents:, note: nil)
      super(loan:, user:)
      @amount_cents, @note = amount_cents, note
    end

    private
      def perform
        open!
        member!
        unless loan.forgiver?(user)
          who = loan.personal? ? loan.borrower.display_name : "the member who asked for it"
          raise Ledger::Error, "Only someone other than #{who} can forgive this loan."
        end
        positive_amount!(@amount_cents)
        remaining = loan.remaining_cents
        raise Ledger::Error, "Only #{fmt(remaining)} is left to forgive." if @amount_cents > remaining
        event!("forgiven", amount_cents: @amount_cents, note: @note.presence)
        close_if_settled!
        loan
      end
  end
end
