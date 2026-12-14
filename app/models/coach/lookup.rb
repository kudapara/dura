module Coach
  # Turns the names the model uses ("groceries", "the piggy") into this
  # household's own records. Only ever searches through the household, so a
  # name can never reach another household's (or a private pocket's)
  # envelopes.
  class Lookup
    PIGGY_WORDS = /\A(the\s+)?(piggy|piggy\s*bank|pig|savings)\z/i

    def initialize(household)
      @household = household
    end

    # Read tools: the first good match (exact name first, then partial).
    def envelope(name)
      scope = @household.envelopes.active
      clean = name.to_s.strip
      scope.where("LOWER(name) = ?", clean.downcase).first ||
        scope.where("name ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(clean)}%").first
    end

    # Drafting a change is stricter: an exact name, the piggy by its nickname,
    # or one unambiguous partial match. Returns [envelope, error].
    def envelope!(name, spendable: false)
      clean = name.to_s.strip
      return [ nil, "Say which envelope." ] if clean.blank?

      scope = spendable ? @household.envelopes.spendable : @household.envelopes.active
      exact = scope.find_by("LOWER(name) = ?", clean.downcase)
      return [ exact, nil ] if exact

      if !spendable && clean.match?(PIGGY_WORDS) && (piggy = @household.piggy) && !piggy.archived?
        return [ piggy, nil ]
      end

      partial = scope.where("name ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(clean)}%").limit(3).to_a
      case partial.size
      when 1 then [ partial.first, nil ]
      when 0 then [ nil, "There is no #{spendable ? "spending " : ""}envelope called #{clean.truncate(40)}." ]
      else [ nil, "#{clean.truncate(40)} could be #{partial.map(&:name).to_sentence(last_word_connector: " or ")}. Ask which one." ]
      end
    end
  end
end
