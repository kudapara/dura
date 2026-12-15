# "Finish the shop": the spend sheet, prefilled from the ticked items (their
# estimates as the amount, their names as the note, the list's envelope).
# Saving goes through Groceries::FinishShop, which records the spend with
# Ledger::RecordSpend and then takes the ticked items off the list.
module GroceryLists
  class FinishesController < ApplicationController
    before_action :set_list

    def new
      @summary = Groceries::Summary.new(@list)
      if @summary.ticked.empty?
        redirect_to grocery_list_path(@list), alert: "Tick what you bought first.", status: :see_other
        return
      end
      prepare_form
      @amount = Money.to_input(@summary.ticked_estimate_cents)
      @note = Groceries::FinishShop.note_for(@list, @summary.ticked)
      @envelope_id = @list.envelope_id
      @cash_envelope_id = @list.envelope_id
    end

    def create
      entry = Groceries::FinishShop.call(list: @list, user: Current.user,
        amount_cents: Money.parse(finish_params[:amount].to_s), budget_envelope_id: finish_params[:envelope_id],
        cash_envelope_id: finish_params[:cash_envelope_id], note: finish_params[:note],
        receipt: finish_params[:receipt_signed_id])
      @effects = [ [ "sfx", 0, "spend" ], [ "toast", 300, "Shop recorded: #{entry.spend.cash_envelope.format_money(entry.spend.amount_cents)}" ] ]
      if turbo_frame_request?
        render :create, formats: :turbo_stream
      else
        flash[:effects] = @effects.to_json
        redirect_to grocery_list_path(@list), notice: "Shop recorded. The ticked items are off the list.", status: :see_other
      end
    end

    private
      def set_list
        @list = Current.household.grocery_lists.find(params[:grocery_list_id])
      end

      def finish_params
        params.fetch(:finish, {}).permit(:amount, :note, :envelope_id, :cash_envelope_id, :receipt_signed_id)
      end

      def prepare_form
        @summary ||= Groceries::Summary.new(@list)
        @snapshot = Ledger::Snapshot.new(Current.household)
        @envelopes = @snapshot.spendable
        if params[:finish]
          @amount = finish_params[:amount]
          @note = finish_params[:note]
          @envelope_id = finish_params[:envelope_id]
          @cash_envelope_id = finish_params[:cash_envelope_id]
        end
      end
  end
end
