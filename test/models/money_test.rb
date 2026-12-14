require "test_helper"

class MoneyTest < ActiveSupport::TestCase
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

  test "round-trips through form input" do
    [ 0, 5, 1250, 1200, 99_999 ].each do |cents|
      assert_equal cents, Money.parse(Money.to_input(cents)) || 0
    end
  end
end
