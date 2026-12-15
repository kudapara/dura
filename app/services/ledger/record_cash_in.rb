module Ledger
  # Electronic money swapped for cash and stuffed into envelopes.
  #   external:income -electronic, external:exchange_cost +(electronic-cash),
  #   each envelope +split. Splits must equal the cash.
  #
  # Multi-currency (R12, F2): every split is in one currency, the cash's. The
  # electronic money may be in another (an FNB Rand account changed for USD
  # notes); then the entry carries the exchange instead of an exchange cost:
  #   external:income -electronic, external:exchange +electronic (its currency),
  #   external:exchange -cash, each envelope +split (the cash's currency).
  class RecordCashIn < Base
    def initialize(household:, user:, funding_source_id:, cash_cents:, splits:, electronic_cents: nil, note: nil, occurred_at: nil,
                   electronic_currency_code: nil)
      super(household:, user:)
      @funding_source_id = funding_source_id
      @cash_cents = cash_cents
      @electronic_given = electronic_cents.present?
      @electronic_cents = electronic_cents.presence || cash_cents
      @splits = splits.to_h
      @note = note
      @occurred_at = occurred_at
      @electronic_currency_code = electronic_currency_code.presence&.upcase
    end

    private
      def perform
        source = household.funding_sources.find(@funding_source_id)
        positive_amount!(@cash_cents, "Cash in hand")
        raise Ledger::Error, "Sent electronically can't be negative." unless @electronic_cents.is_a?(Integer) && @electronic_cents >= 0

        splits = @splits.transform_keys(&:to_s).select { |_, cents| cents.to_i != 0 }
        raise Ledger::Error, "Put the cash into at least one envelope." if splits.empty?
        raise Ledger::Error, "Splits can't be negative." if splits.values.any? { |c| !c.is_a?(Integer) || c.negative? }
        envelopes = splits.keys.map { |id| envelope!(id) }
        currency = envelopes.first.currency_code
        if (other = envelopes.find { it.currency_code != currency })
          raise Ledger::Error, "#{envelopes.first.name} holds #{envelopes.first.currency.name} and #{other.name} holds " \
            "#{other.currency.name}. Cash in one currency at a time."
        end
        allocated = splits.values.sum
        unless allocated == @cash_cents
          raise Ledger::Error, "Splits add up to #{household.format_money(allocated, currency)} but you have " \
            "#{household.format_money(@cash_cents, currency)} in cash."
        end
        electronic_currency = @electronic_currency_code || currency
        unless Money::Currency.known?(electronic_currency) || electronic_currency == household.currency_code
          raise Ledger::Error, "Pick the currency the money arrived in."
        end
        cross = electronic_currency != currency
        raise Ledger::Error, "Say how much arrived electronically." if cross && !(@electronic_given && @electronic_cents.positive?)

        entry = new_entry("cash_in", note: @note, occurred_at: @occurred_at)
        add_posting(entry, "External", "income", -@electronic_cents, currency: electronic_currency)
        if cross
          add_posting(entry, "External", "exchange", @electronic_cents, currency: electronic_currency)
          add_posting(entry, "External", "exchange", -@cash_cents, currency: currency)
        else
          add_posting(entry, "External", "exchange_cost", @electronic_cents - @cash_cents, currency: currency)
        end
        envelopes.each { |e| add_posting(entry, "Envelope", e.id, splits[e.id.to_s], currency: e.currency_code) }
        entry.build_cash_in(household: household, funding_source: source, electronic_cents: @electronic_cents, cash_cents: @cash_cents,
          currency_code: currency, electronic_currency_code: electronic_currency)
        saved = save_and_apply!(entry)
        # It may answer an expected pay date. Matching never moves money and
        # never fails the cash-in (ExpectedIncomes::Match).
        ExpectedIncomes::Match.auto_apply(household, saved)
        saved
      end
  end
end
