module Ledger
  # A display-only home-currency figure for amounts held in several
  # currencies (K6, R21, D8). Each foreign amount is converted at the
  # household's last exchange rate for that currency (Ledger::ExchangeRates),
  # rounded half up, and the result names every rate and the date it was set:
  #
  #   ≈ $412.30 (ZiG at 32 per $1, set 11 Dec)
  #
  # Never stored and never used for budgets, IOUs, piggy progress or loans.
  # When a currency has never been exchanged there is no honest figure, so
  # there is none (missing lists those currencies).
  class HomeTotal
    Result = Data.define(:cents, :rates, :missing, :text)

    def initialize(household)
      @household = household
      @rates = Ledger::ExchangeRates.new(household)
    end

    # amounts: { "USD" => 12_000, "ZWG" => 340_000, ... }. nil when there is
    # only the home currency (nothing to approximate).
    def call(amounts)
      home = @household.currency_code
      foreign = amounts.reject { |code, cents| code == home || cents.to_i.zero? }
      return nil if foreign.empty?

      total = Money.new(amounts[home].to_i, @household.currency)
      rates, missing = [], []
      foreign.each do |code, cents|
        remembered = @rates.last(code, home)
        next missing << code unless remembered
        total += remembered.rate.convert(Money.new(cents.to_i, @household.currency_for(code)))
        rates << [ code, remembered ]
      end
      Result.new(cents: missing.empty? ? total.cents : nil, rates: rates, missing: missing, text: text(total, rates, missing))
    end

    private
      def text(total, rates, missing)
        if missing.any?
          names = missing.map { @household.currency_for(it).name }.to_sentence
          return "No ≈ total yet: change some #{names} once to set a rate."
        end
        home_symbol = @household.currency_symbol
        named = rates.map do |code, r|
          "#{@household.symbol_for(code)} at #{r.rate.inverse.per_major_text} per #{home_symbol}1, set #{I18n.l(r.on, format: :short)}"
        end
        "≈ #{@household.format_money(total.cents)} (#{named.join("; ")})"
      end
  end
end
