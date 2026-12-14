module Debts
  # "Correct the balance": a new figure from a statement, kept in the history.
  class BalancesController < BaseController
    def new
      prepare_form
    end

    def create
      Debts::CorrectBalance.call(debt: @debt, user: Current.user,
        balance_cents: Money.parse(balance_params[:balance].to_s), note: balance_params[:note])
      redirect_to debt_path(@debt), notice: "Balance corrected to #{money(@debt.reload.balance_cents)}.", status: :see_other
    end

    private
      def balance_params = params.fetch(:correction, {}).permit(:balance, :note)

      def prepare_form
        @values = balance_params
      end
  end
end
