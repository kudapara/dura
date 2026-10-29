module Loans
  # The forms on an open loan (repay, reschedule, forgive). Each opens as a
  # sheet over the loan page; success goes back to the loan page, a refusal
  # re-renders the form with the service's message.
  class BaseController < ApplicationController
    include LoanScoped

    before_action :set_loan
    rescue_from Ledger::Error, with: :form_error

    private
      def set_loan
        @loan = Current.household.loans.find(params[:loan_id])
      end

      def money(cents) = Current.household.format_money(cents)

      def back_to_loan(notice)
        redirect_to loan_path(@loan), notice: notice, status: :see_other
      end

      def form_error(error)
        @error = error.message
        prepare_form
        render :new, status: :unprocessable_entity
      end

      def prepare_form; end
  end
end
