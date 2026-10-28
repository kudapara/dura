module Loans
  # R11 / D4: someone other than the borrower forgives any part of what's
  # left. No cash moves.
  class ForgivenessesController < BaseController
    def new
      prepare_form
    end

    def create
      amount = Money.parse(params.dig(:forgiveness, :amount).to_s)
      Loans::Forgive.call(loan: @loan, user: Current.user, amount_cents: amount, note: params.dig(:forgiveness, :note))
      @loan.reload
      back_to_loan(@loan.closed? ? "Forgave #{money(amount)}. Nothing is left: the loan is closed." : "Forgave #{money(amount)}.")
    end

    private
      def prepare_form
        @values = params.fetch(:forgiveness, {}).permit(:amount, :note)
      end
  end
end
