class SpendsController < ApplicationController
  before_action :set_envelope

  def new
    prepare_form
    @amount = params[:amount]
    @note = params[:note]
  end

  def create
    entry = Ledger::RecordSpend.call(
      household: Current.household, user: Current.user, budget_envelope_id: @envelope.id,
      cash_envelope_id: spend_params[:cash_envelope_id], amount_cents: Money.parse(spend_params[:amount]),
      note: spend_params[:note], receipts: receipt_signed_ids
    )
    Receipts::ExtractJob.perform_later(entry.id) if entry.receipts.attached? && Rails.configuration.x.receipt_reading
    render_ledger_success(entry, effects: effects_for(entry))
  end

  private
    def set_envelope
      @envelope = Current.household.envelopes.spendable.find(params[:envelope_id])
    end

    def prepare_form
      @snapshot = Ledger::Snapshot.new(Current.household)
      @cash_envelopes = @snapshot.spendable
      @amount = spend_params[:amount] if params[:spend]
      @note = spend_params[:note] if params[:spend]
      @cash_envelope_id = params[:spend] ? spend_params[:cash_envelope_id] : @envelope.id
    end

    def spend_params
      params.fetch(:spend, {}).permit(:amount, :note, :cash_envelope_id, :receipt_signed_id, receipt_signed_ids: [])
    end

    def receipt_signed_ids
      (Array(spend_params[:receipt_signed_ids]) + Array(spend_params[:receipt_signed_id])).compact_blank
    end

    def effects_for(entry)
      spend = entry.spend
      fmt = ->(c) { Current.household.format_money(c) }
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
