module Ledger
  # The remembered rate (R8, AE4): the household's most recent live exchange
  # for a pair of currencies, inverted exactly when only the other direction
  # has been used. There is no rate table to maintain and nothing is fetched.
  class ExchangeRates
    Remembered = Data.define(:rate, :on)

    def initialize(household)
      @household = household
    end

    def last(from_code, to_code)
      return nil if from_code == to_code
      exchange = @household.exchanges.live
        .where(from_currency_code: [ from_code, to_code ], to_currency_code: [ from_code, to_code ])
        .order("entries.occurred_at DESC, exchanges.id DESC").first
      return nil unless exchange
      rate = exchange.rate
      rate = rate.inverse if exchange.from_currency_code != from_code
      Remembered.new(rate: rate, on: exchange.entry.occurred_at.in_time_zone(@household.zone).to_date)
    end

    # Every currency held by the household, against the home currency, with
    # the date each rate was set: what a "≈" total needs (K6, R21).
    def to_home(codes)
      home = @household.currency_code
      (codes - [ home ]).index_with { |code| last(code, home) }
    end
  end
end
