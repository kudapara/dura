module Loans
  # R10: spread what's left over a new number of months. The total never
  # changes and there is no penalty (D3, L-4).
  class ReschedulesController < BaseController
    def new
      prepare_form
    end

    def create
      Loans::Reschedule.call(loan: @loan, user: Current.user, months: whole_number(params.dig(:reschedule, :months)),
        start_on: date_param(params.dig(:reschedule, :start_on)))
      back_to_loan("New plan saved. The total is the same: #{money(@loan.total_cents)}.")
    end

    private
      def prepare_form
        @values = params.fetch(:reschedule, {}).permit(:months, :start_on)
      end
  end
end
