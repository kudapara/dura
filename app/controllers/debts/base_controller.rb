module Debts
  # The forms on a debt (log a payment, correct the balance). Each opens as a
  # sheet over the debt page; success goes back to it, a refusal re-renders
  # the form with the service's message.
  class BaseController < ApplicationController
    before_action :set_debt
    rescue_from Ledger::Error, with: :form_error

    private
      def set_debt
        @debt = Current.household.debts.find(params[:debt_id])
      end

      def money(cents) = Current.household.format_money(cents)

      def form_error(error)
        @error = error.message
        prepare_form
        render :new, status: :unprocessable_entity
      end

      def prepare_form; end
  end
end
