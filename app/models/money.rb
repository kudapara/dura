# Money is always integer cents. This is the only place that converts between
# user-entered strings and cents, and between cents and display strings.
class Money
  # Parses "12", "12.5", "$1,200.50" into cents. Returns nil for unparseable input.
  def self.parse(input)
    return input if input.is_a?(Integer)
    str = input.to_s.strip.gsub(/[^\d.\-]/, "")
    return nil if str.blank? || str == "." || str == "-"
    (BigDecimal(str) * 100).round(0, half: :up).to_i
  rescue ArgumentError
    nil
  end

  # 1250 => "$12.50", 1200 => "$12", -500 => "-$5", 123456700 => "$1,234,567".
  def self.format(cents, symbol: "$")
    cents = cents.to_i
    abs = cents.abs
    whole = (abs / 100).to_s.gsub(/\B(?=(\d{3})+(?!\d))/, ",")
    body = (abs % 100).zero? ? whole : Kernel.format("%s.%02d", whole, abs % 100)
    "#{"-" if cents.negative?}#{symbol}#{body}"
  end

  # Plain decimal string for form values: 1250 => "12.5", 1200 => "12", 0 => "".
  def self.to_input(cents)
    return "" if cents.to_i.zero?
    (BigDecimal(cents.to_i) / 100).to_s("F").sub(/\.0\z/, "")
  end
end
