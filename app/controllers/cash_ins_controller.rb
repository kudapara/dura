class CashInsController < ApplicationController
  def new
    prepare_form
  end

  def create
    splits = cash_in_params.fetch(:splits, {}).to_h.transform_values { |v| Money.parse(v) }.compact
    entry = Ledger::RecordCashIn.call(household: Current.household, user: Current.user,
      funding_source_id: cash_in_params[:funding_source_id], electronic_cents: Money.parse(cash_in_params[:electronic]),
      cash_cents: Money.parse(cash_in_params[:cash].presence || cash_in_params[:electronic]), splits: splits,
      note: cash_in_params[:note])
    render_ledger_success(entry, effects: effects_for(entry))
  end

  private
    def prepare_form
      @snapshot = Ledger::Snapshot.new(Current.household)
      @sources = Current.household.funding_sources.active
      @values = params[:cash_in] ? cash_in_params : {}
      @source_id = @values[:funding_source_id].presence || @sources.first&.id
    end

    def cash_in_params
      params.fetch(:cash_in, {}).permit(:funding_source_id, :electronic, :cash, :note, splits: {})
    end

    def effects_for(entry)
      postings = entry.envelope_postings
      piggy_id = Current.household.piggy&.id
      effects = postings.each_with_index.flat_map { |p, k| [ [ "fly", k * 180, nil, p.envelope_id ], [ "sfx", k * 180, "paper" ] ] }
      done = postings.size * 180
      effects << [ "sfx", done + 200, "chaching" ] << [ "confetti", done + 200, 40 ]
      effects << [ "coins", done + 400 ] << [ "sfx", done + 400, "oink" ] if postings.any? { |p| p.envelope_id == piggy_id }
      effects
    end
end
