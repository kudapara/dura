class WriteOffsController < ApplicationController
  def new
    prepare_form
  end

  def create
    entry = Ledger::WriteOff.call(household: Current.household, user: Current.user,
      debtor_id: write_off_params[:debtor_id], creditor_id: write_off_params[:creditor_id],
      amount_cents: Money.parse(write_off_params[:amount]), note: write_off_params[:note])
    w = entry.write_off
    debtor = Current.household.envelopes.find(w.debtor_envelope_id)
    creditor = Current.household.envelopes.find(w.creditor_envelope_id)
    effects = [ [ "sfx", 0, "paper" ], [ "toast", 0, "🤝 #{debtor.name} no longer owes #{creditor.name}" ] ]
    render_ledger_success(entry, effects: effects)
  end

  private
    def prepare_form
      source = params[:write_off] ? write_off_params : params
      @debtor = Current.household.envelopes.find(source[:debtor_id])
      @creditor = Current.household.envelopes.find(source[:creditor_id])
      @owed = Ious::Calculator.new(Current.household).owed(@debtor.id, @creditor.id)
      @amount = params[:write_off] ? write_off_params[:amount] : Money.to_input(@owed)
      @note = params[:write_off] ? write_off_params[:note] : nil
    end

    def write_off_params
      params.fetch(:write_off, {}).permit(:debtor_id, :creditor_id, :amount, :note)
    end
end
