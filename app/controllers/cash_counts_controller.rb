class CashCountsController < ApplicationController
  before_action :set_envelope

  def new
    prepare_form
  end

  def create
    count = Ledger::ReconcileCount.call(household: Current.household, user: Current.user,
      envelope_id: @envelope.id, counted_cents: Money.parse(count_params[:counted]), reason: count_params[:reason])
    effects = if count.matched?
      [ [ "sfx", 0, "settle" ], [ "toast", 0, "#{@envelope.name}: counted and correct" ] ]
    else
      diff = Current.household.format_money(count.difference_cents)
      diff = "+#{diff}" if count.difference_cents.positive?
      [ [ "sfx", 0, "close" ], [ "toast", 0, "#{@envelope.name} adjusted by #{diff}" ] ]
    end

    if params[:step].present?
      flash[:effects] = effects.to_json
      redirect_to count_everything_path(step: params[:step]), status: :see_other
    else
      render_ledger_success(count.entry, effects: effects)
    end
  end

  private
    def set_envelope
      @envelope = Current.household.envelopes.active.find(params[:envelope_id])
    end

    def prepare_form
      @counted = params[:cash_count] ? count_params[:counted] : nil
      @reason = params[:cash_count] ? count_params[:reason] : nil
      @step = params[:step]
    end

    def count_params
      params.fetch(:cash_count, {}).permit(:counted, :reason)
    end
end
