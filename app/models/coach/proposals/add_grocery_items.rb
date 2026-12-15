module Coach
  module Proposals
    # "Add milk, bread and 2 kg rice to the shopping list", or "what I need
    # for spaghetti bolognese for 4" (the model lists the ingredients) ->
    # Groceries::AddItems, so each item gets the list's own aisle suggestion
    # and estimate, exactly as if a member typed it. Anything already open on
    # the list is left off, at draft and again at confirm. A plan, never money.
    class AddGroceryItems < Base
      MAX_ITEMS = Groceries::AddItems::MAX
      CARD_NAMES = 5

      tool_description "Draft adding items to the household's shared shopping list. For a dish or a meal, list the ingredients it needs " \
        "(scaled to the people they mention). Items already on the list are left off by the app. Nothing is added until the person confirms the card."
      tool_param :items, description: "The items, separated by semicolons, at most #{MAX_ITEMS}. Put a quantity after a colon, " \
        "e.g. \"Milk; Bread: 2 loaves; Rice: 2 kg; Onions: 3\". Names only, no prices.", required: true
      tool_param :list, description: "Name of the shopping list, only when the household has more than one", required: false

      attribute :list_id, :integer
      attribute :items, default: -> { [] }   # [{ "name" => "Rice", "quantity" => "2 kg" }]
      attribute :skipped, default: -> { [] } # names already on the list when drafted

      validate :list_in_household
      validate :items_valid

      def self.from_tool(args, household:, user:)
        list, error = Lookup.new(household).grocery_list!(args[:list])
        return error if error

        wanted = parse(args[:items])
        return "Name at least one item." if wanted.empty?
        return "Keep it to #{MAX_ITEMS} items on one card." if wanted.size > MAX_ITEMS

        on_list = list.items.open.pluck(:name)
        skipped, items = wanted.partition { |item| on_list.any? { Groceries::Matcher.same_item?(it, item["name"]) } }
        if items.empty?
          return "#{skipped.map { it["name"] }.to_sentence} #{skipped.size == 1 ? "is" : "are"} already on #{list.name}. Nothing to add: tell them."
        end

        new(household: household, user: user, list_id: list.id, items: items, skipped: skipped.map { it["name"] })
      end

      # "Milk; Rice: 2 kg" -> [{ "name" => "Milk" }, { "name" => "Rice", "quantity" => "2 kg" }],
      # the same thing twice kept once. Commas split too when there are no
      # semicolons or new lines ("milk, bread, rice").
      def self.parse(text)
        text = text.is_a?(Array) ? text.join(";") : text.to_s
        parts = text.match?(/[;\n]/) ? text.split(/[;\n]/) : text.split(",")
        parts.filter_map do |part|
          name, quantity = part.split(":", 2).map { it.to_s.squish }
          next if name.blank?
          { "name" => name, "quantity" => quantity.presence }.compact
        end.uniq { Groceries::Aisles.normalize(it["name"]) }
      end

      def summary
        names = items.map { it["name"] }
        shown = names.size > CARD_NAMES ? names.first(CARD_NAMES - 1) + [ "#{names.size - CARD_NAMES + 1} more" ] : names
        "Add #{shown.to_sentence} to #{list.name}"
      end

      # One small line per item (quantity, suggested aisle, the list's own
      # estimate when it finds one), then what was left off and the total of
      # the estimates. Estimates are in the household currency, as on the list.
      def detail
        estimates = items.map { price_history.estimate_cents(it["name"]) }
        lines = items.zip(estimates).map do |item, cents|
          [ [ item["name"], item["quantity"] ].compact.join(", "), Groceries::Aisles.label(Groceries::Aisles.suggest(item["name"])),
            ("~#{money(cents)} est." if cents) ].compact.join(" · ")
        end
        lines << "Already on your list, so left off: #{skipped.to_sentence}." if skipped.any?
        known = estimates.compact
        if known.any?
          lines << "About #{money(known.sum)} estimated#{" for #{known.size} of #{items.size} items" if known.size < items.size}, from your own receipts. Never a quote."
        end
        lines
      end

      # Told back to the model with the draft, so it can say what was left off.
      def tool_note
        "Left off because they are already on #{list.name}: #{skipped.to_sentence}. Tell them." if skipped.any?
      end

      def apply!
        added, left_off = Groceries::AddItems.call(list: list, user: user, items: items)
        raise Failed, "Everything on this card is already on #{list.name}." if added.empty?
        text = "Added #{added.size == 1 ? added.first.name : "#{added.size} items"} to #{list.name}."
        text += " Already there: #{left_off.to_sentence}." if left_off.any?
        { "text" => text, "path" => Rails.application.routes.url_helpers.grocery_list_path(list) }
      end

      private
        def list = @list ||= list_id && household.grocery_lists.active.find_by(id: list_id)
        def price_history = @price_history ||= Groceries::PriceHistory.new(household)

        def list_in_household
          errors.add(:base, "That shopping list isn't one of this household's open lists.") unless list
        end

        def items_valid
          unless items.is_a?(Array) && items.all? { it.is_a?(Hash) && it["name"].is_a?(String) && (it["quantity"].nil? || it["quantity"].is_a?(String)) }
            return errors.add(:base, "The items on this card can't be read.")
          end
          errors.add(:base, "Name at least one item.") if items.empty?
          errors.add(:base, "Keep it to #{MAX_ITEMS} items on one card.") if items.size > MAX_ITEMS
          items.each do |item|
            if item["name"].blank? || item["name"].length > GroceryItem::NAME_LENGTH
              errors.add(:base, "Each item needs a name of up to #{GroceryItem::NAME_LENGTH} characters.")
            elsif item["quantity"].to_s.length > GroceryItem::QUANTITY_LENGTH
              errors.add(:base, "#{item["name"].truncate(30)}: keep the quantity short.")
            end
          end
          errors.add(:base, "The items on this card can't be read.") unless skipped.is_a?(Array) && skipped.all?(String)
        end
    end
  end
end
