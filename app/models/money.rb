# Money is always integer minor units (cents). This is the only place that
# converts between user-entered strings and cents, and between cents and
# display strings.
#
# A Money value is an immutable count of minor units plus a Money::Currency
# (multi-currency design D9). It adds, subtracts and compares only within one
# currency and raises Money::CurrencyMismatch otherwise; it never holds a float.
# The class methods stay the cents-in, string-out helpers every screen uses;
# they assume the caller already knows the currency (its symbol).
#
# Display rule (BRAND.md, direction.png), in every currency: every amount
# shows its minor units, so columns of figures line up ($46.00, not $46),
# thousands are grouped, and a negative amount takes a true minus sign
# (U+2212), never a hyphen.
class Money
  include Comparable

  MINUS = "−".freeze

  class CurrencyMismatch < ArgumentError
    def initialize(a, b) = super("can't combine #{a} with #{b}: convert with an exchange first")
  end

  attr_reader :cents, :currency

  def initialize(cents, currency)
    raise ArgumentError, "money is whole minor units, got #{cents.inspect}" unless cents.is_a?(Integer)
    @cents = cents
    @currency = currency.is_a?(Currency) ? currency : Currency.fetch(currency)
    freeze
  end

  def self.zero(currency) = new(0, currency)

  def code = currency.code

  def +(other) = Money.new(cents + same!(other).cents, currency)
  def -(other) = Money.new(cents - same!(other).cents, currency)
  def -@ = Money.new(-cents, currency)
  def abs = Money.new(cents.abs, currency)

  def <=>(other)
    return nil unless other.is_a?(Money)
    cents <=> same!(other).cents
  end

  def ==(other) = other.is_a?(Money) && currency == other.currency && cents == other.cents
  alias_method :eql?, :==
  def hash = [ cents, currency.code ].hash

  def zero? = cents.zero?
  def positive? = cents.positive?
  def negative? = cents.negative?

  def format(symbol: currency.symbol) = currency.format(cents, symbol: symbol)
  alias_method :to_s, :format

  def inspect = "#<Money #{format} #{code}>"

  # Parses "12", "12.5", "$1,200.50", "−5" into minor units. Returns nil for
  # unparseable input. minor_units comes from the currency (all of today's
  # have two).
  def self.parse(input, minor_units: 2)
    return input if input.is_a?(Integer)
    str = input.to_s.strip.tr(MINUS, "-").gsub(/[^\d.\-]/, "")
    return nil if str.blank? || str == "." || str == "-"
    (BigDecimal(str) * 10**minor_units).round(0, half: :up).to_i
  rescue ArgumentError
    nil
  end

  # 1250 => "$12.50", 1200 => "$12.00", -500 => "−$5.00", 123456700 => "$1,234,567.00".
  # A currency with no minor units shows none.
  def self.format(cents, symbol: "$", minor_units: 2)
    cents = cents.to_i
    abs = cents.abs
    subunit = 10**minor_units
    whole = (abs / subunit).to_s.gsub(/\B(?=(\d{3})+(?!\d))/, ",")
    body = minor_units.zero? ? whole : "#{whole}.#{Kernel.format("%0#{minor_units}d", abs % subunit)}"
    "#{MINUS if cents.negative?}#{symbol}#{body}"
  end

  # Plain decimal string for form values: 1250 => "12.50", 1200 => "12", 0 => "".
  def self.to_input(cents, minor_units: 2)
    return "" if cents.to_i.zero?
    return Kernel.format("%d", cents.to_i) if minor_units.zero?
    Kernel.format("%.#{minor_units}f", BigDecimal(cents.to_i) / 10**minor_units).sub(/\.0+\z/, "")
  end

  private
    def same!(other)
      raise ArgumentError, "not money: #{other.inspect}" unless other.is_a?(Money)
      raise CurrencyMismatch.new(code, other.code) unless other.currency == currency
      other
    end
end
