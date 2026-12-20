module Catalogue
  # Splits an amount of cents across weights so the parts add up exactly
  # (largest remainder). Used where a spend has no printed price per item.
  module Shares
    module_function

    def split(total_cents, weights)
      sum = weights.sum
      return weights.map { 0 } if sum.zero? || total_cents <= 0
      exact = weights.map { |w| total_cents * w.to_r / sum }
      parts = exact.map(&:floor)
      order = exact.each_with_index.sort_by { |value, i| [ -(value - value.floor), i ] }.map(&:last)
      order.first(total_cents - parts.sum).each { |i| parts[i] += 1 }
      parts
    end
  end
end
