# Record a spend: one sheet, amount first, then the envelope as a row of chips
# (the one it was opened from, or the last one this person spent from, comes
# first and is selected). Reached as /spends/new from anywhere, or as
# /envelopes/:id/spends/new from an envelope. Note, date, the cash it was paid
# with and the receipt sit behind "More".
class SpendsController < ApplicationController
  before_action :set_envelope

  def new
    prepare_form
    @amount = params[:amount] if params[:amount].present?
    @note = params[:note] if params[:note].present?
  end

  def create
    budget = Current.household.envelopes.spendable.find_by(id: spend_params[:envelope_id].presence || @envelope&.id)
    spend = { budget_envelope_id: budget&.id, cash_envelope_id: spend_params[:cash_envelope_id].presence,
      amount_cents: Money.parse(spend_params[:amount]), note: spend_params[:note], receipts: receipt_signed_ids,
      occurred_at: occurred_at }
    entry = if budget && spend_params[:change_from_id].present?
      change_then_pay(budget, spend)
    else
      Ledger::RecordSpend.call(household: Current.household, user: Current.user, **spend)
    end
    Receipts::ExtractJob.perform_later(entry.id) if entry.receipts.attached? && Rails.configuration.x.receipt_reading
    render_ledger_success(entry, effects: effects_for(entry))
  end

  private
    # F1: the price is in this envelope's currency but the notes handed over
    # were another's. Exchange them into the cash envelope, then pay.
    def change_then_pay(budget, spend)
      from = Current.household.envelopes.active.find(spend_params[:change_from_id])
      cash_id = spend[:cash_envelope_id].presence || budget.id
      Ledger::ExchangeThenSpend.call(household: Current.household, user: Current.user,
        exchange: { from_id: from.id, to_id: cash_id,
                    from_cents: Money.parse(spend_params[:change_handed], minor_units: from.currency.minor_units),
                    to_cents: Money.parse(spend_params[:change_worth], minor_units: budget.currency.minor_units) },
        spend: spend)
    end

    def set_envelope
      @envelope = Current.household.envelopes.spendable.find(params[:envelope_id]) if params[:envelope_id]
    end

    def prepare_form
      @snapshot = Ledger::Snapshot.new(Current.household)
      # D6: the cash for a spend is in the budget's currency. Every spendable
      # envelope is listed; spend_controller.js offers only the ones in the
      # chosen envelope's currency (and RecordSpend refuses the rest).
      @cash_envelopes = @snapshot.spendable
      @choices = chip_order(@snapshot.spendable)
      @selected_id = (params[:spend] && spend_params[:envelope_id].presence) || @envelope&.id || @choices.first&.id
      @selected_currency = @choices.find { it.id.to_s == @selected_id.to_s }&.currency_code
      # F1, change then pay: notes of another currency, at the remembered
      # rate for each pair (spend_controller.js picks the pair that applies).
      if @snapshot.multi_currency?
        @change_envelopes = @snapshot.envelopes
        rates = Ledger::ExchangeRates.new(Current.household)
        codes = @snapshot.currency_codes
        @remembered = codes.product(codes).reject { |a, b| a == b }.to_h do |from, to|
          r = rates.last(from, to)
          [ "#{from}>#{to}", r && { num: r.rate.ratio.numerator, den: r.rate.ratio.denominator,
            last: "Last used #{r.rate.describe}, #{I18n.l(r.on, format: :short)}" } ]
        end.compact
      else
        @change_envelopes = []
      end
      if params[:spend]
        @amount = spend_params[:amount]
        @note = spend_params[:note]
        @date = spend_params[:date]
        @cash_envelope_id = spend_params[:cash_envelope_id]
      end
      @date = Current.household.today.iso8601 if @date.blank?
      @field_error, @error = @error, nil if @error.to_s.match?(/amount/i)
    end

    # The envelope it was opened from, then the envelopes this person spent
    # from most recently, then the rest in table order.
    def chip_order(envelopes)
      recent = Current.household.spends.joins(:entry)
        .where(entries: { created_by_id: Current.user.id, reversed_entry_id: nil })
        .group(:budget_envelope_id).order(Arel.sql("MAX(entries.occurred_at) DESC")).limit(12).pluck(:budget_envelope_id)
      rank = recent.each_with_index.to_h
      first = @envelope&.id
      envelopes.each_with_index.sort_by { |e, i| [ e.id == first ? 0 : 1, rank.fetch(e.id, 99), i ] }.map(&:first)
    end

    def occurred_at
      date = begin
        Date.iso8601(spend_params[:date].to_s)
      rescue Date::Error
        nil
      end
      return nil if date.nil? || date == Current.household.today
      raise Ledger::Error, "A spend can't be dated in the future." if date > Current.household.today
      Current.household.zone.local(date.year, date.month, date.day, 12)
    end

    def spend_params
      params.fetch(:spend, {}).permit(:amount, :note, :envelope_id, :cash_envelope_id, :date, :receipt_signed_id,
        :change_from_id, :change_handed, :change_worth, receipt_signed_ids: [])
    end

    def receipt_signed_ids
      (Array(spend_params[:receipt_signed_ids]) + Array(spend_params[:receipt_signed_id])).compact_blank
    end

    def effects_for(entry)
      spend = entry.spend
      budget = spend.budget_envelope
      fmt = ->(c) { Current.household.format_money(c, spend.cash_envelope.currency_code) }
      # The fly step plays the spend cue; the toast offers the way back
      # (lib/fx.js toast with an action, the one toast component).
      amount = fmt.(spend.amount_cents)
      effects = [ [ "fly", 0, spend.cash_envelope_id, nil ],
        [ "toast", 0, "Recorded #{amount} from #{budget.name}",
          { action: { label: "Undo", href: reverse_entry_path(entry), method: "post" } } ] ]
      if spend.borrowed?
        effects << [ "toast", 600, "#{spend.cash_envelope.name} lent #{budget.name} #{fmt.(spend.amount_cents)}" ]
      end
      if budget.budget?
        spent = Ledger::Snapshot.new(Current.household).spent_cents(budget)
        if spent > budget.monthly_budget_cents && spent - spend.amount_cents <= budget.monthly_budget_cents
          effects << [ "toast", 900, "#{budget.name} is now over budget" ]
        end
      end
      effects
    end
end
