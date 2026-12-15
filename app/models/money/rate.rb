class Money
  # An exchange rate is never stored and never a float (design D3/D4): it is
  # the exact ratio of the two amounts that changed hands, in minor units.
  # Rate.between($1, ZiG 30) says "30 ZiG per $1" exactly.
  class Rate
    attr_reader :from_currency, :to_currency, :ratio

    def self.between(from, to)
      raise ArgumentError, "an exchange needs two amounts above zero" unless from.cents.positive? && to.cents.positive?
      new(from.currency, to.currency, Rational(to.cents, from.cents))
    end

    # From a typed rate like "30" (to-units per one from-unit). Parsed with
    # BigDecimal, kept as a Rational. Returns nil for unparseable input.
    def self.parse(input, from:, to:)
      str = input.to_s.strip.delete(",")
      return nil unless str.match?(/\A\d+(\.\d+)?\z/)
      per_major = BigDecimal(str).to_r
      return nil unless per_major.positive?
      new(from, to, per_major * to.subunit / from.subunit)
    end

    def initialize(from_currency, to_currency, ratio)
      @from_currency, @to_currency, @ratio = from_currency, to_currency, Rational(ratio)
      freeze
    end

    # Converts a from-currency amount, rounding half up to the target's minor
    # unit (rounding rules 2 and 3: a prefill or a "≈" figure, never a posting).
    def convert(money)
      raise Money::CurrencyMismatch.new(money.currency, from_currency) unless money.currency == from_currency
      Money.new(round_half_up(money.cents * ratio), to_currency)
    end

    def inverse = Rate.new(to_currency, from_currency, 1 / ratio)

    # Target units for one source unit, as an exact Rational: 30 for ZiG per $1.
    def per_major = ratio * from_currency.subunit / to_currency.subunit

    # "30" or "0.0333": four significant decimals at most, for display only.
    def per_major_text(places: 4)
      value = per_major
      return value.to_i.to_s if value.denominator == 1
      BigDecimal(value.numerator).div(value.denominator, 12).round(places, half: :up).to_s("F").sub(/0+\z/, "").sub(/\.\z/, "")
    end

    # "30 ZiG per $1" / "1 ZiG = $0.0333".
    def describe = "#{to_currency.symbol}#{per_major_text} per #{from_currency.symbol}1"

    def ==(other) = other.is_a?(Rate) && from_currency == other.from_currency && to_currency == other.to_currency && ratio == other.ratio
    alias_method :eql?, :==

    def hash = [ from_currency, to_currency, ratio ].hash

    private
      def round_half_up(value)
        value = Rational(value)
        sign = value.negative? ? -1 : 1
        sign * (value.abs + Rational(1, 2)).floor
      end
  end
end
