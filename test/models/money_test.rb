require "test_helper"

class MoneyTest < ActiveSupport::TestCase
  USD = Money::Currency.fetch("USD")
  ZWG = Money::Currency.fetch("ZWG")
  ZAR = Money::Currency.fetch("ZAR")

  test "parses user input into integer cents" do
    assert_equal 1200, Money.parse("12")
    assert_equal 1250, Money.parse("12.5")
    assert_equal 120_050, Money.parse("$1,200.50")
    assert_equal 1, Money.parse("0.005")
    assert_equal 999, Money.parse(999)
  end

  test "rejects blank and garbage input" do
    assert_nil Money.parse("")
    assert_nil Money.parse(nil)
    assert_nil Money.parse("abc")
    assert_nil Money.parse(".")
  end

  test "never uses floats" do
    assert_equal 30, Money.parse("0.1") + Money.parse("0.2")
    assert_raises(ArgumentError) { Money.new(1.5, "USD") }
    assert_raises(ArgumentError) { Money.new(BigDecimal("1"), "USD") }
  end

  test "always shows cents and uses a true minus sign" do
    assert_equal "$12.00", Money.format(1200)
    assert_equal "$12.50", Money.format(1250)
    assert_equal "\u2212$5.00", Money.format(-500)
    assert_equal "R0.00", Money.format(0, symbol: "R")
  end

  test "groups thousands, and the display string parses back" do
    assert_equal "$1,250.00", Money.format(125_000)
    assert_equal "\u2212$1,000.99", Money.format(-100_099)
    assert_equal(-100_099, Money.parse(Money.format(-100_099)))
    assert_equal "$1,234,567.00", Money.format(123_456_700)
    assert_equal 123_456_700, Money.parse(Money.format(123_456_700))
  end

  test "a currency without minor units shows none" do
    assert_equal "\u2212\u00a51,200", Money.format(-1200, symbol: "\u00a5", minor_units: 0)
    assert_equal "1200", Money.to_input(1200, minor_units: 0)
  end

  test "round-trips through form input" do
    [ 0, 5, 1250, 1200, 99_999 ].each do |cents|
      assert_equal cents, Money.parse(Money.to_input(cents)) || 0
    end
  end

  test "the registry knows the household currencies with their symbols and minor units" do
    assert_equal %w[USD ZWG ZAR BWP GBP EUR].sort, Money::Currency.codes.sort
    assert_equal "ZiG", ZWG.symbol
    assert_equal 2, ZWG.minor_units
    assert_equal ZAR, Money::Currency.for_symbol("R")
    assert_equal ZWG, Money::Currency.for_symbol("ZiG")
    assert_nil Money::Currency.for_symbol("US$")
    assert_raises(ArgumentError) { Money::Currency.fetch("XYZ") }
    assert Money::Currency.known?("zwg")
  end

  test "every symbol a household could pick before currencies maps to a currency" do
    Household::CURRENCY_SYMBOLS.each { |s| assert Money::Currency.for_symbol(s), s }
  end

  test "a money value formats in its own currency" do
    assert_equal "$12.50", Money.new(1250, "USD").format
    assert_equal "ZiG300.00", Money.new(30_000, ZWG).format
    assert_equal "ZiG1,250.00", Money.new(125_000, ZWG).format
    assert_equal "\u2212R5.00", Money.new(-500, ZAR).format
    assert_equal "ZiG12.50", Money.new(1250, ZWG).to_s
    assert_equal "R74.99", Money.new(7499, ZAR).format
    assert_equal "US$5.00", Money.new(500, USD).format(symbol: "US$")
  end

  test "adds and compares only within one currency" do
    assert_equal Money.new(350, USD), Money.new(100, USD) + Money.new(250, USD)
    assert_equal Money.new(-150, USD), Money.new(100, USD) - Money.new(250, USD)
    assert Money.new(1, USD) < Money.new(2, USD)
    assert_raises(Money::CurrencyMismatch) { Money.new(100, USD) + Money.new(100, ZWG) }
    assert_raises(Money::CurrencyMismatch) { Money.new(100, USD) < Money.new(100, ZWG) }
    refute_equal Money.new(100, USD), Money.new(100, ZWG)
    assert Money.new(100, USD).frozen?
  end

  test "a rate is the exact ratio of the two amounts" do
    rate = Money::Rate.between(Money.new(100, USD), Money.new(3000, ZWG))
    assert_equal Rational(30), rate.per_major
    assert_equal "30", rate.per_major_text
    assert_equal "ZiG30 per $1", rate.describe
    assert_equal "0.0333", rate.inverse.per_major_text
    assert_equal Money.new(9000, ZWG), rate.convert(Money.new(300, USD))
    assert_equal Money.new(300, USD), rate.inverse.convert(Money.new(9000, ZWG))
    assert_instance_of Rational, rate.ratio
  end

  test "conversion rounds half up to the target's minor unit" do
    rate = Money::Rate.between(Money.new(300, USD), Money.new(1000, ZWG)) # 3.333… ZiG per $1
    assert_equal Money.new(333, ZWG), rate.convert(Money.new(100, USD))
    half = Money::Rate.between(Money.new(2, USD), Money.new(1, ZWG)) # 0.5 cents per cent
    assert_equal Money.new(1, ZWG), half.convert(Money.new(1, USD))
    assert_equal Money.new(-1, ZWG), half.convert(Money.new(-1, USD))
    assert_raises(Money::CurrencyMismatch) { half.convert(Money.new(1, ZAR)) }
  end

  test "parses a typed rate without floats" do
    rate = Money::Rate.parse("32.5", from: USD, to: ZWG)
    assert_equal Rational(65, 2), rate.per_major
    assert_equal Money.new(3250, ZWG), rate.convert(Money.new(100, USD))
    assert_nil Money::Rate.parse("abc", from: USD, to: ZWG)
    assert_nil Money::Rate.parse("0", from: USD, to: ZWG)
    assert_raises(ArgumentError) { Money::Rate.between(Money.new(0, USD), Money.new(1, ZWG)) }
  end
end
