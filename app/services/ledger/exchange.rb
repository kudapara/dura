module Ledger
  # Change notes of one currency for another (multi-currency design D3,
  # R6-R10): how much left one envelope, how much arrived in another. Both
  # amounts are what changed hands, so nothing is converted and the rate is
  # exact. An optional fee kept by the changer is booked to
  # external:exchange_cost in the currency it was kept in (the from side).
  #
  #   from envelope      -(from + fee)   from currency
  #   external:exchange  +from           from currency
  #   external:exchange_cost +fee        from currency
  #   external:exchange  -to             to currency
  #   to envelope        +to             to currency
  #
  # Undo is the ordinary Ledger::Reverse: every posting mirrored, per currency.
  class Exchange < Base
    def initialize(household:, user:, from_id:, to_id:, from_cents:, to_cents:, fee_cents: 0, note: nil, occurred_at: nil)
      super(household:, user:)
      @from_id, @to_id = from_id, to_id
      @from_cents, @to_cents, @fee_cents = from_cents, to_cents, fee_cents.presence || 0
      @note, @occurred_at = note, occurred_at
    end

    # A typed rate (R24: one the person gave) turned into the arriving amount,
    # rounded half up to the target's minor unit. The person confirms it.
    def self.to_cents_at(rate_text, from_cents:, from:, to:)
      rate = Money::Rate.parse(rate_text, from: from.currency, to: to.currency)
      rate&.convert(Money.new(from_cents, from.currency))&.cents
    end

    private
      def perform
        from = envelope!(@from_id)
        to = envelope!(@to_id)
        raise Ledger::Error, "Pick two different envelopes." if from.id == to.id
        if from.currency_code == to.currency_code
          raise Ledger::Error, "#{from.name} and #{to.name} hold the same currency. Use Move cash instead."
        end
        positive_amount!(@from_cents, "What you handed over")
        positive_amount!(@to_cents, "What you got")
        raise Ledger::Error, "The fee can't be negative." unless @fee_cents.is_a?(Integer) && @fee_cents >= 0

        entry = new_entry("exchange", note: @note, occurred_at: @occurred_at)
        add_posting(entry, "Envelope", from.id, -(@from_cents + @fee_cents), currency: from.currency_code)
        add_posting(entry, "External", "exchange", @from_cents, currency: from.currency_code)
        add_posting(entry, "External", "exchange_cost", @fee_cents, currency: from.currency_code)
        add_posting(entry, "External", "exchange", -@to_cents, currency: to.currency_code)
        add_posting(entry, "Envelope", to.id, @to_cents, currency: to.currency_code)
        entry.build_exchange(household: household, from_envelope: from, to_envelope: to,
          from_cents: @from_cents, to_cents: @to_cents, fee_cents: @fee_cents,
          from_currency_code: from.currency_code, to_currency_code: to.currency_code)
        save_and_apply!(entry)
      end
  end
end
