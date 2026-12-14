# The exchange sheet (multi-currency R6-R10): money of one currency out of
# this envelope, money of another into a second envelope, at the rate the two
# amounts make. Writes go through Ledger::Exchange.
class ExchangesController < ApplicationController
  before_action :set_envelope

  def new
    prepare_form
  end

  def create
    to = Current.household.envelopes.active.find_by(id: exchange_params[:to_id])
    from_cents = Money.parse(exchange_params[:from_amount], minor_units: @envelope.currency.minor_units)
    to_cents = to && Money.parse(exchange_params[:to_amount], minor_units: to.currency.minor_units)
    entry = Ledger::Exchange.call(household: Current.household, user: Current.user,
      from_id: @envelope.id, to_id: to&.id, from_cents: from_cents, to_cents: to_cents,
      fee_cents: Money.parse(exchange_params[:fee], minor_units: @envelope.currency.minor_units) || 0,
      note: exchange_params[:note])
    render_ledger_success(entry, effects: [ [ "fly", 0, @envelope.id, to.id ], [ "sfx", 0, "paper" ],
      [ "toast", 300, entry.exchange.summary(Current.household) ] ])
  end

  private
    def set_envelope
      @envelope = Current.household.envelopes.active.find(params[:envelope_id])
    end

    def prepare_form
      @snapshot = Ledger::Snapshot.new(Current.household)
      @targets = @snapshot.envelopes.reject { |e| e.currency_code == @envelope.currency_code }
      @to_id = params[:exchange] ? exchange_params[:to_id] : params[:to_id]
      @to_id = @targets.first&.id if @to_id.blank?
      @from_amount = params[:exchange] ? exchange_params[:from_amount] : params[:from_amount]
      @to_amount = exchange_params[:to_amount] if params[:exchange]
      @fee = exchange_params[:fee] if params[:exchange]
      @note = exchange_params[:note] if params[:exchange]
      rates = Ledger::ExchangeRates.new(Current.household)
      @remembered = @targets.map(&:currency_code).uniq.index_with { |code| rates.last(@envelope.currency_code, code) }
    end

    def exchange_params
      params.fetch(:exchange, {}).permit(:to_id, :from_amount, :to_amount, :fee, :note)
    end
end
