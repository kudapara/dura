class SpendsController < ApplicationController
  before_action :set_envelope

  def new
    prepare_form
    @amount = params[:amount]
    @note = params[:note]
  end

  def create
  def create
    spend = { budget_envelope_id: @envelope.id, cash_envelope_id: spend_params[:cash_envelope_id],
      amount_cents: Money.parse(spend_params[:amount]), note: spend_params[:note], receipts: receipt_signed_ids }
    entry = if spend_params[:change_from_id].present?
      change_then_pay(spend)
    else
      Ledger::RecordSpend.call(household: Current.household, user: Current.user, **spend)
    end
    Receipts::ExtractJob.perform_later(entry.id) if entry.receipts.attached? && Rails.configuration.x.receipt_reading
    render_ledger_success(entry, effects: effects_for(entry))
  end

  private
    # F1: the price is in this envelope's currency but the notes handed over
    # were another's. Exchange them into the cash envelope, then pay.
    def change_then_pay(spend)
      from = Current.household.envelopes.active.find(spend_params[:change_from_id])
      cash_id = spend[:cash_envelope_id].presence || @envelope.id
      Ledger::ExchangeThenSpend.call(household: Current.household, user: Current.user,
        exchange: { from_id: from.id, to_id: cash_id,
                    from_cents: Money.parse(spend_params[:change_handed], minor_units: from.currency.minor_units),
                    to_cents: Money.parse(spend_params[:change_worth], minor_units: @envelope.currency.minor_units) },
        spend: spend)
    end

    def set_envelope
      @envelope = Current.household.envelopes.spendable.find(params[:envelope_id])
    end

    def prepare_form
      @snapshot = Ledger::Snapshot.new(Current.household)
      # D6: the cash for a spend is in the budget's currency.
      @cash_envelopes = @snapshot.spendable.select { it.currency_code == @envelope.currency_code }
      @change_envelopes = @snapshot.envelopes.reject { it.currency_code == @envelope.currency_code }
      rates = Ledger::ExchangeRates.new(Current.household)
      @remembered = @change_envelopes.map(&:currency_code).uniq.index_with { rates.last(it, @envelope.currency_code) }
      @amount = spend_params[:amount] if params[:spend]
      @note = spend_params[:note] if params[:spend]
      @cash_envelope_id = params[:spend] ? spend_params[:cash_envelope_id] : @envelope.id
    end

    def spend_params
      params.fetch(:spend, {}).permit(:amount, :note, :cash_envelope_id, :receipt_signed_id, :change_from_id, :change_handed, :change_worth, receipt_signed_ids: [])
    end

    def receipt_signed_ids
      (Array(spend_params[:receipt_signed_ids]) + Array(spend_params[:receipt_signed_id])).compact_blank
    end

    def effects_for(entry)
      spend = entry.spend
      fmt = ->(c) { Current.household.format_money(c, @envelope.currency_code) }
      effects = [ [ "fly", 0, spend.cash_envelope_id, nil ], [ "sfx", 0, "chaching" ] ]
      if spend.borrowed?
        effects << [ "toast", 500, "🪢 #{spend.cash_envelope.name} lent #{@envelope.name} #{fmt.(spend.amount_cents)}" ]
      end
      if @envelope.budget?
        spent = Ledger::Snapshot.new(Current.household).spent_cents(@envelope)
        if spent > @envelope.monthly_budget_cents && spent - spend.amount_cents <= @envelope.monthly_budget_cents
          effects << [ "sfx", 900, "thud" ] << [ "toast", 900, "#{@envelope.name} just went over budget" ]
        end
      end
      effects
    end
end
