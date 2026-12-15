class CashInsController < ApplicationController
  def new
    prepare_form
  end

  def create
    splits = cents_by_id(:splits)
    repayments = cents_by_id(:repayments)
    # N3: "Repay piggy" rows ride on the cash-in (Loans::CashIn); without them
    # it is a plain Ledger::RecordCashIn.
    entry = Loans::CashIn.call(household: Current.household, user: Current.user,
      funding_source_id: cash_in_params[:funding_source_id], electronic_cents: Money.parse(cash_in_params[:electronic]),
      cash_cents: Money.parse(cash_in_params[:cash].presence || cash_in_params[:electronic]), splits: splits,
      repayments: repayments, note: cash_in_params[:note], electronic_currency_code: cash_in_params[:electronic_currency_code].presence)
    render_ledger_success(entry, effects: effects_for(entry))
  end

  private
    def prepare_form
      @snapshot = Ledger::Snapshot.new(Current.household)
      @sources = Current.household.funding_sources.active
      @values = params[:cash_in] ? cash_in_params : {}
      @source_id = @values[:funding_source_id].presence || @sources.first&.id
      # R12: a cash-in stuffs envelopes of one currency (the home one unless
      # another is picked); the money may have arrived in another.
      codes = @snapshot.currency_codes
      @currency = codes.include?(params[:currency].to_s) ? params[:currency].to_s : (@values[:currency].presence_in(codes) || Current.household.currency_code)
      @currencies = codes
      @envelopes = @snapshot.envelopes.select { it.currency_code == @currency }
      @electronic_currency = @values[:electronic_currency_code].presence || @currency
      piggy = @snapshot.piggy
      @repayment_rows = piggy.nil? || piggy.currency_code == @currency ? Loans::CashIn.rows(Current.household, Current.user) : []
    end

    # {"12" => "40"} => {"12" => 4000}; absent or blank amounts drop out.
    def cents_by_id(key)
      (cash_in_params[key]&.to_h || {}).transform_values { |v| Money.parse(v) }.compact
    end

    def cash_in_params
      params.fetch(:cash_in, {}).permit(:funding_source_id, :electronic, :cash, :note, :currency, :electronic_currency_code,
        splits: {}, repayments: {})
    end

    def effects_for(entry)
      postings = entry.envelope_postings
      piggy_id = Current.household.piggy&.id
      # One dot (and one drop cue) per envelope filled; the piggy gets its own
      # save. lib/fx.js plays the cue with each step.
      envelope_postings = postings.reject { |p| p.envelope_id == piggy_id }
      effects = envelope_postings.each_with_index.map { |p, k| [ "fly", k * 180, nil, p.envelope_id, "drop" ] }
      effects << [ "coins", envelope_postings.size * 180 + 200 ] if postings.any? { |p| p.envelope_id == piggy_id }
      effects
    end
end
