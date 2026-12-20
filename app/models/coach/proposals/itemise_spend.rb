module Coach
  module Proposals
    # "That $10 at the market was tomatoes and onions" -> Catalogue::Itemise.
    # Lists what a spend already recorded bought; the spend itself, and every
    # balance, stays exactly as it is.
    class ItemiseSpend < Base
      LOOK_BACK_DAYS = 60
      MAX_ITEMS = 30

      tool_description "Draft the list of what a spend the household already recorded was for, item by item " \
        "(\"that 10 dollars at the market was tomatoes and onions\"). It changes no amount or balance. " \
        "Nothing is saved until they confirm the card."
      tool_param :amount, type: :number, description: "The amount of the spend, to find it", required: true
      tool_param :items, description: "What was bought, one item per line, with its price after the name when the person gave one " \
        "(\"tomatoes 2.50\\nonions\"). Leave the price off when they didn't say", required: true
      tool_param :envelope, description: "The envelope the spend was from, when they said or when several spends have that amount", required: false
      tool_param :date, description: "YYYY-MM-DD the spend was made, when they said or when several spends have that amount", required: false

      attribute :entry_id, :integer
      attribute :items_text, :string

      validate :spend_can_be_listed
      validate :items_fit

      def self.from_tool(args, household:, user:)
        cents = cents_from(args[:amount])
        return "Say how much the spend was." unless cents.is_a?(Integer) && cents.positive?
        date, error = date_from(args[:date])
        return error if error
        spends = household.spends.joins(:entry).merge(Entry.live).where(amount_cents: cents)
          .where(entries: { occurred_at: (household.today - LOOK_BACK_DAYS).beginning_of_day.. })
        if args[:envelope].present?
          envelope, error = Lookup.new(household).envelope!(args[:envelope], spendable: true)
          return error if error
          spends = spends.where(budget_envelope_id: envelope.id)
        end
        found = spends.includes(:entry, :budget_envelope).order("entries.occurred_at DESC").limit(20).to_a
        found = found.select { it.entry.occurred_at.in_time_zone(household.zone).to_date == date } if date
        return "There is no spend of #{household.format_money(cents)} in the last #{LOOK_BACK_DAYS} days#{" on that date" if date}. Ask them to check the amount." if found.empty?
        if found.size > 1 && found.map { it.entry.occurred_at.to_date }.uniq.size > 1
          days = found.map { "#{I18n.l(it.entry.occurred_at.in_time_zone(household.zone).to_date, format: "%-d %b")} from #{it.budget_envelope.name}" }.uniq
          return "Several spends are #{household.format_money(cents)}: #{days.first(5).to_sentence}. Ask which one." if days.size > 1
        end
        new(household: household, user: user, entry_id: found.first.entry_id, items_text: args[:items].to_s.strip)
      end

      def summary
        "List what the #{money(spend.amount_cents)} spend from #{envelope_label(spend.budget_envelope)} on #{date(spent_on)} was: #{items.map { it[:name] }.to_sentence}"
      end

      def detail
        priced = items.select { it[:amount_cents] }
        lines = priced.map { "#{it[:name]} #{money(it[:amount_cents])}" }
        rest = items.size - priced.size
        left = spend.amount_cents - priced.sum { it[:amount_cents] }
        lines << "The other #{rest == 1 ? "item gets" : "#{rest} items share"} the #{money(left)} left, marked as about." if rest.positive?
        lines << "The spend and every balance stay as they are."
        lines
      end

      def apply!
        lines = Catalogue::Itemise.call(entry: entry, items: items)
        { "text" => "Listed #{lines.size} #{"item".pluralize(lines.size)} on the #{money(spend.amount_cents)} spend.",
          "path" => Rails.application.routes.url_helpers.entries_path }
      rescue Catalogue::Error => e
        raise Failed, e.message
      end

      private
        def entry = @entry ||= entry_id && household.entries.where(kind: "spend").find_by(id: entry_id)
        def spend = entry.spend
        def spent_on = entry.occurred_at.in_time_zone(household.zone).to_date
        def items = @items ||= Catalogue::Itemise.parse(items_text)

        def spend_can_be_listed
          return errors.add(:base, "That spend isn't one of this household's.") unless entry&.spend
          return errors.add(:base, "That spend was undone.") unless entry.reversible?
          errors.add(:base, "That spend already lists what was bought.") if entry.purchase_lines.where.not(source: "manual").exists?
        end

        def items_fit
          return if errors.any?
          return errors.add(:base, "Name at least one item.") if items.empty?
          return errors.add(:base, "Keep it to #{MAX_ITEMS} items on one card.") if items.size > MAX_ITEMS
          priced = items.filter_map { it[:amount_cents] }
          left = spend.amount_cents - priced.sum
          if priced.any? { !it.is_a?(Integer) || it <= 0 } || left.negative? || left < items.size - priced.size
            errors.add(:base, "The items add up to more than the #{money(spend.amount_cents)} spent.")
          end
        end
    end
  end
end
