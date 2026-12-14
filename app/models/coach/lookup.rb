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

    # The shopping list to draft into, as strictly: with no name, the only
    # active list; with a name, an exact or one unambiguous partial match.
    # Several lists and no name asks which. Returns [list, error].
    def grocery_list!(name)
      lists = @household.grocery_lists.active.ordered
      clean = name.to_s.strip
      if clean.blank?
        all = lists.limit(4).to_a
        return [ all.first, nil ] if all.size == 1
        return [ nil, "There is no shopping list yet. They can start one on the Shopping page." ] if all.empty?
        return [ nil, "There are several shopping lists: #{lists.pluck(:name).to_sentence}. Ask which one." ]
      end

      exact = lists.find_by("LOWER(name) = ?", clean.downcase)
      return [ exact, nil ] if exact

      partial = lists.where("name ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(clean)}%").limit(3).to_a
      case partial.size
      when 1 then [ partial.first, nil ]
      when 0 then [ nil, "There is no shopping list called #{clean.truncate(40)}. Lists: #{lists.pluck(:name).to_sentence.presence || "none yet"}." ]
      else [ nil, "#{clean.truncate(40)} could be #{partial.map(&:name).to_sentence(last_word_connector: " or ")}. Ask which one." ]
      end
    end
  end
end
