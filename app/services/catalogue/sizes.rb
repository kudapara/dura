module Catalogue
  # Pack sizes as numbers, so two packs of the same thing can be compared per
  # gram or per millilitre. "2L" -> [2000, "ml"], "700g" -> [700, "g"].
  module Sizes
    UNITS = { "kg" => [ 1000, "g" ], "g" => [ 1, "g" ], "ml" => [ 1, "ml" ], "l" => [ 1000, "ml" ],
              "lt" => [ 1000, "ml" ], "ltr" => [ 1000, "ml" ], "litre" => [ 1000, "ml" ], "litres" => [ 1000, "ml" ],
              "liter" => [ 1000, "ml" ], "liters" => [ 1000, "ml" ] }.freeze

    module_function

    # The same pack whatever the spelling: "2 L", "2l" and "2000ml".
    def key(size)
      amount, unit = measure(size)
      amount ? "#{amount.to_s("F").sub(/\.0\z/, "")}#{unit}" : size.to_s.downcase.delete(" ").presence
    end

    # [BigDecimal amount, "g" | "ml"], or nil when the size is not a weight or volume.
    def measure(size)
      m = size.to_s.downcase.delete(" ").match(/\A(\d+(?:[.,]\d+)?)([a-z]+)\z/) or return
      factor, unit = UNITS[m[2]]
      factor ? [ BigDecimal(m[1].tr(",", ".")) * factor, unit ] : nil
    end
  end
end
