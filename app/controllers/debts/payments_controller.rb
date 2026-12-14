module Debts
  # "Log a payment": the balance comes down and the history keeps it. Picking
  # an envelope also records the payment as an ordinary spend from it.
  class PaymentsController < BaseController
    def new
      prepare_form
    end

    def create
      Debts::Pay.call(debt: @debt, user: Current.user, amount_cents: Money.parse(payment_params[:amount].to_s),
        note: payment_params[:note], record_spend_from: payment_params[:record_spend_from])
      @debt.reload
      notice = if @debt.paid_off?
        "Logged. That's the whole of #{@debt.name}: it's paid off."
      else
        "Logged. #{money(@debt.balance_cents)} left on #{@debt.name}."
      end
      notice += payment_params[:record_spend_from].present? ? " The spend is recorded too." : " Nothing moved in your envelopes."
      redirect_to debt_path(@debt), notice: notice, status: :see_other
    end

    private
      def payment_params = params.fetch(:payment, {}).permit(:amount, :note, :record_spend_from)

      def prepare_form
        @values = payment_params
        @snapshot = Ledger::Snapshot.new(Current.household)
        @envelopes = @snapshot.spendable
      end
  end
end
