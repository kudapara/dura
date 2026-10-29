module Loans
  # "Repay" on a loan page (N3): any amount up to what's left, out of cycle.
  # Joint: from a household envelope. Personal: the borrower, from their
  # pocket (only they ever see the pocket's envelopes here).
  class RepaymentsController < BaseController
    before_action -> { redirect_to loan_path(@loan), alert: cannot_repay, status: :see_other unless @loan.repayer?(Current.user) }

    def new
      prepare_form
    end

    def create
      amount = Money.parse(params.dig(:repayment, :amount).to_s)
      Loans::Repay.call(loan: @loan, user: Current.user, amount_cents: amount,
        from_envelope_id: params.dig(:repayment, :from_envelope_id).presence, note: params.dig(:repayment, :note))
      @loan.reload
      back_to_loan(@loan.closed? ? "Repaid #{money(amount)}. That's the whole loan: it's closed." : "Repaid #{money(amount)} to the piggy.")
    end

    private
      def prepare_form
        @values = params.fetch(:repayment, {}).permit(:amount, :from_envelope_id, :note)
        @envelopes = if @loan.personal?
          @loan.pocket.envelopes.spendable.ordered.to_a
        else
          Current.household.envelopes.spendable.ordered.to_a
        end
      end

      def cannot_repay
        return "This loan isn't open." unless @loan.open?
        if @loan.personal?
          "Only #{@loan.borrower.display_name} can repay this loan, from their pocket."
        else
          "Only members can repay this loan."
        end
      end
  end
end
