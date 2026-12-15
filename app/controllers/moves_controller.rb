class MovesController < ApplicationController
  before_action :set_envelope

  def new
    prepare_form
  end

  def create
    from_id = move_params[:from_id].presence || @envelope.id
    entry = Ledger::MoveCash.call(household: Current.household, user: Current.user,
      from_id: from_id, to_id: move_params[:to_id], amount_cents: Money.parse(move_params[:amount]), note: move_params[:note],
      attributed_to_id: move_params[:attributed_to_id])
    from, to = entry.envelope_postings.partition { |p| p.amount_cents.negative? }.map { |ps| ps.first.envelope_id }
    to_envelope = Current.household.envelopes.find(to)
    effects = if to_envelope.piggy?
      [ [ "coins", 0 ] ]
    else
      [ [ "fly", 0, from, to, "move" ], [ "toast", 0, "Moved #{Current.household.format_money(entry.envelope_postings.find { it.amount_cents.positive? }.amount_cents, to_envelope.currency_code)} to #{to_envelope.name}" ] ]
    end
    render_ledger_success(entry, effects: effects)
  end

  private
    def set_envelope
      @envelope = Current.household.envelopes.active.find(params[:envelope_id])
    end

    def prepare_form
      @snapshot = Ledger::Snapshot.new(Current.household)
      # Cash moves within one currency (another one is an exchange).
      @targets = @snapshot.envelopes.reject { |e| e.id == @envelope.id || e.currency_code != @envelope.currency_code }
      @to_id = params[:move] ? move_params[:to_id] : params[:to_id]
      @amount = move_params[:amount] if params[:move]
      @note = move_params[:note] if params[:move]
      @attributed_to_id = move_params[:attributed_to_id] if params[:move]
      @field_error, @error = @error, nil if @error.to_s.match?(/amount/i)
    end

    def move_params
      params.fetch(:move, {}).permit(:from_id, :to_id, :amount, :note, :attributed_to_id)
    end
end
