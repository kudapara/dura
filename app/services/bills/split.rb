module Bills
  # Integer-cent arithmetic for splitting one amount between members. Pure:
  # no records, no money moved.
  #
  # The rule for the odd cent is deterministic: every member first gets the
  # floor of their exact share, then the cents left over go one each to the
  # members with the largest fractional remainder, ties broken by the lowest
  # user id. An equal split of 10.01 between users 3 and 7 is therefore
  # { 3 => 501, 7 => 500 }, and the parts always add up to the amount.
  module Split
    module_function

    # weights: { user_id => non-negative Integer }. All zero (or nothing
    # positive) splits equally.
    def apportion(amount_cents, weights)
      return {} if weights.empty?
      weights = weights.transform_values(&:to_i)
      total = weights.values.sum
      return equal(amount_cents, weights.keys) unless total.positive?

      parts = weights.transform_values { |w| amount_cents * w / total }
      left = amount_cents - parts.values.sum
      weights.keys.sort_by { |id| [ -((amount_cents * weights[id]) % total), id ] }.first(left).each { |id| parts[id] += 1 }
      parts
    end

    def equal(amount_cents, user_ids)
      apportion(amount_cents, user_ids.uniq.index_with(1))
    end
  end
end
