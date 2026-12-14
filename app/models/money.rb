# Money is always integer cents. This is the only place that converts between
# user-entered strings and cents, and between cents and display strings.
#
# Display rule (BRAND.md, direction.png): every amount shows its cents, so
# columns of figures line up ($46.00, not $46), thousands are grouped, and a
# negative amount takes a true minus sign (U+2212), never a hyphen.
class Money
  MINUS = "−".freeze

  # Parses "12", "12.5", "$1,200.50", "−5" into cents. Returns nil for unparseable input.
  def self.parse(input)
    return input if input.is_a?(Integer)
    str = input.to_s.strip.tr(MINUS, "-").gsub(/[^\d.\-]/, "")
    return nil if str.blank? || str == "." || str == "-"
    (BigDecimal(str) * 100).round(0, half: :up).to_i
  rescue ArgumentError
    nil
  end

  # 1250 => "$12.50", 1200 => "$12.00", -500 => "−$5.00", 123456700 => "$1,234,567.00".
  def self.format(cents, symbol: "$")
    cents = cents.to_i
    abs = cents.abs
    whole = (abs / 100).to_s.gsub(/\B(?=(\d{3})+(?!\d))/, ",")
    "#{MINUS if cents.negative?}#{symbol}#{whole}.#{Kernel.format("%02d", abs % 100)}"
  end

  # Plain decimal string for form values: 1250 => "12.5", 1200 => "12", 0 => "".
  def self.to_input(cents)
    return "" if cents.to_i.zero?
    Kernel.format("%.2f", BigDecimal(cents.to_i) / 100).sub(/\.00\z/, "")
  end
end
