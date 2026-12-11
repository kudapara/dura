class SettlementsController < ApplicationController
  def new
    prepare_form
  end

  def create
    entry = Ledger::Settle.call(household: Current.household, user: Current.user,
      debtor_id: settle_params[:debtor_id], creditor_id: settle_params[:creditor_id],
      amount_cents: Money.parse(settle_params[:amount]), note: settle_params[:note])
    debtor, creditor = entry.envelope_postings.sort_by(&:amount_cents).map(&:envelope_id)
    amount = entry.envelope_postings.map(&:amount_cents).max
    effects = [ [ "fly", 0, debtor, creditor ], [ "sfx", 0, "paper" ], [ "sfx", 0, "coin" ],
      [ "toast", 0, "🤝 #{Current.household.envelopes.find(creditor).name} got its #{Current.household.format_money(amount)} back" ] ]
    render_ledger_success(entry, effects: effects)
  end

  private
    def prepare_form
      source = params[:settlement] ? settle_params : params
      @debtor = Current.household.envelopes.find(source[:debtor_id])
      @creditor = Current.household.envelopes.find(source[:creditor_id])
      @owed = Ious::Calculator.new(Current.household).owed(@debtor.id, @creditor.id)
      @amount = params[:settlement] ? settle_params[:amount] : Money.to_input(@owed)
      @note = settle_params[:note] if params[:settlement]
    end

    def settle_params
      params.fetch(:settlement, {}).permit(:debtor_id, :creditor_id, :amount, :note)
    end
end
