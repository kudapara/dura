class Money
  # The one currency registry (multi-currency design D9). A currency is a code,
  # a symbol and how many minor units it has: two decimals is a property of
  # the currency, not of the code. Display is the symbol straight before the
  # amount, as Dura has always shown it ("$12.50", "R74.99", "ZiG300").
  Currency = Data.define(:code, :name, :symbol, :minor_units) do
    def self.all = Currency::REGISTRY.values

    def self.codes = Currency::REGISTRY.keys

    def self.known?(code) = Currency::REGISTRY.key?(code.to_s.upcase)

    def self.find(code) = Currency::REGISTRY[code.to_s.upcase]

    def self.fetch(code)
      find(code) || raise(ArgumentError, "unknown currency #{code.inspect}")
    end

    # The symbols a household could already pick before currencies existed,
    # mapped to the currency each one means (K7: the code follows the symbol).
    def self.for_symbol(symbol)
      all.find { |c| c.symbol == symbol.to_s.strip }
    end

    def subunit = 10**minor_units

    def format(cents, symbol: self.symbol) = Money.format(cents, symbol: symbol, minor_units: minor_units)

    def label = name == symbol ? name : "#{name} (#{symbol})"

    def to_s = code
  end

  class Currency
    REGISTRY = [
      new(code: "USD", name: "US dollar", symbol: "$", minor_units: 2),
      # ZiG: ISO 4217 ZWG, numeric 924, two minor units (RBZ, 2024). K8: cents shown.
      new(code: "ZWG", name: "ZiG", symbol: "ZiG", minor_units: 2),
      new(code: "ZAR", name: "Rand", symbol: "R", minor_units: 2),
      new(code: "BWP", name: "Pula", symbol: "P", minor_units: 2),
      new(code: "GBP", name: "Pound", symbol: "£", minor_units: 2),
      new(code: "EUR", name: "Euro", symbol: "€", minor_units: 2)
    ].index_by(&:code).freeze
  end
end
