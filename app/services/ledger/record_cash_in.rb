module Ledger
  # Electronic money swapped for cash and stuffed into envelopes.
  #   external:income -electronic, external:exchange_cost +(electronic-cash),
  #   each envelope +split. Splits must equal the cash.
  class RecordCashIn < Base
    def initialize(household:, user:, funding_source_id:, cash_cents:, splits:, electronic_cents: nil, note: nil, occurred_at: nil)
      super(household:, user:)
      @funding_source_id = funding_source_id
      @cash_cents = cash_cents
      @electronic_cents = electronic_cents.presence || cash_cents
      @splits = splits.to_h
      @note = note
      @occurred_at = occurred_at
    end

    private
      def perform
        source = household.funding_sources.find(@funding_source_id)
        positive_amount!(@cash_cents, "Cash in hand")
        raise Ledger::Error, "Sent electronically can't be negative." unless @electronic_cents.is_a?(Integer) && @electronic_cents >= 0

        splits = @splits.transform_keys(&:to_s).select { |_, cents| cents.to_i != 0 }
        raise Ledger::Error, "Put the cash into at least one envelope." if splits.empty?
        raise Ledger::Error, "Splits can't be negative." if splits.values.any? { |c| !c.is_a?(Integer) || c.negative? }
        allocated = splits.values.sum
        unless allocated == @cash_cents
          raise Ledger::Error, "Splits add up to #{household.format_money(allocated)} but you have #{household.format_money(@cash_cents)} in cash."
        end

        envelopes = splits.keys.map { |id| envelope!(id) }

        entry = new_entry("cash_in", note: @note, occurred_at: @occurred_at)
        currency = envelopes.first.currency_code
        add_posting(entry, "External", "income", -@electronic_cents, currency: currency)
        add_posting(entry, "External", "exchange_cost", @electronic_cents - @cash_cents, currency: currency)
        envelopes.each { |e| add_posting(entry, "Envelope", e.id, splits[e.id.to_s], currency: e.currency_code) }
        entry.build_cash_in(household: household, funding_source: source, electronic_cents: @electronic_cents, cash_cents: @cash_cents,
          currency_code: currency, electronic_currency_code: currency)
        saved = save_and_apply!(entry)
        # It may answer an expected pay date. Matching never moves money and
        # never fails the cash-in (ExpectedIncomes::Match).
        ExpectedIncomes::Match.auto_apply(household, saved)
        saved
      end
  end
end
