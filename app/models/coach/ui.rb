module Coach
  # Rich answers (PRD §8.7): small UI blocks under a coach reply.
  #
  # The model asks for a block with the `show` tool: a component from the
  # fixed set below plus a ref to a tool result it already has (or an
  # envelope's name). The server builds the block from that result, so every
  # amount, date and label in it was computed by the app, never typed by the
  # model. The model's only free text is an optional title, which may not
  # contain digits (so it can't smuggle in an amount) and falls back to a
  # default.
  #
  # A built block is a small Hash stored on CoachMessage#blocks. Rendering
  # checks it again against its component (valid_block?); an unknown or
  # malformed block shows its plain-text fallback instead, or nothing.
  # Partials: app/views/coaches/blocks/_<type>.html.erb.
  module Ui
    MAX_ROWS = 12
    TITLE_LIMIT = 40

    # Which list in which tool's result a breakdown / bar chart shows, and
    # which keys hold the label, the amount and (optionally) the "of" amount.
    LISTS = {
      "spending_by_envelope" => { path: [ :envelopes ], label: :name, value: :spent, of: :budget },
      "month_recap" => { path: [ :top_envelopes ], label: :name, value: :spent },
      "savings_goals" => { path: [ :goals ], label: :envelope, value: :saved, of: :target },
      "bills_due" => { path: [ :bills ], label: :name, value: :remaining },
      "plan" => { path: [ :payday_plan, :lines ], label: :envelope, value: :amount },
      "entries" => { path: [ :entries ], label: ->(row) { [ row[:date], row[:note] || row[:kind] ].compact.join(" · ") }, value: :amount }
    }.freeze

    module_function

    def components = [ Figure, Breakdown, BarChart, Progress, EnvelopeCard, BillsList, ShoppingList ]
    def component_names = components.map(&:type)
    def component_help = components.map { "#{it.type} (#{it.help})" }.join(", ")
    def find(type) = components.find { it.type == type.to_s }

    # spec: what the model asked for. Returns [block, nil] or [nil, error].
    def build(spec, turn:, household:)
      component = find(spec[:component]) or return [ nil, "Unknown component. Use one of: #{component_names.join(", ")}." ]
      block = component.build(spec, turn: turn, household: household)
      return [ nil, block ] if block.is_a?(String)
      block["title"] = title(spec[:title]) || block["title"]
      [ block.merge("type" => component.type), nil ]
    end

    # The component for a stored block, or nil when it shouldn't render.
    def component_for(block)
      return nil unless block.is_a?(Hash)
      component = find(block["type"])
      component if component&.valid_block?(block)
    end

    def fallback_text(block)
      text = block.is_a?(Hash) ? block["text"] : nil
      text.is_a?(String) ? text.truncate(400) : nil
    end

    def title(text)
      clean = text.to_s.squish
      return nil if clean.blank? || clean.match?(/[\d$€£¥₹]/)
      clean.truncate(TITLE_LIMIT)
    end

    # ---- helpers shared by the components ----

    def source!(spec, turn, tools = nil)
      ref = spec[:source].to_s.strip
      return "Give the ref of a tool result (like r1) as source." if ref.blank?
      result = turn.result(ref) or return "There is no tool result called #{ref.truncate(10)}. Call a tool first."
      return "#{ref} comes from #{result[:tool]}; this component needs #{tools.to_sentence(last_word_connector: " or ")}." if tools && !tools.include?(result[:tool])
      result
    end

    def rows_from(result)
      list = LISTS[result[:tool]] or return "#{result[:tool]} has no list to show."
      rows = result[:data].dig(*list[:path])
      return "That result has no list to show." unless rows.is_a?(Array)
      rows.first(MAX_ROWS).filter_map do |row|
        value = row[list[:value]]
        next unless value.is_a?(Amount)
        of = list[:of] && row[list[:of]]
        label = list[:label].respond_to?(:call) ? list[:label].call(row) : row[list[:label]]
        { "label" => label.to_s.truncate(60), "cents" => value.cents, "of_cents" => of.is_a?(Amount) ? of.cents : nil }.compact
      end
    end

    def money(household, cents, code = nil) = household.format_money(cents, code)

    def int?(value) = value.is_a?(Integer)
    def str?(value) = value.is_a?(String)
    def rows_valid?(rows, &check) = rows.is_a?(Array) && rows.size <= MAX_ROWS && rows.all? { it.is_a?(Hash) && str?(it["label"]) && check.call(it) }

    class Figure
      KINDS = %w[money count percent date].freeze
      def self.type = "figure"
      def self.help = "one number from a result, with source and field"

      def self.build(spec, turn:, household:)
        result = Ui.source!(spec, turn)
        return result if result.is_a?(String)
        field = spec[:field].to_s.strip
        value = result[:data][field.to_sym] if field.present?
        kind, stored, shown =
          case value
          when Amount then [ "money", value.cents, Ui.money(household, value.cents) ]
          when Integer then field.match?(/percent|pct/) ? [ "percent", value, "#{value}%" ] : [ "count", value, value.to_s ]
          when /\A\d{4}-\d{2}-\d{2}\z/ then [ "date", value, I18n.l(Date.iso8601(value), format: "%-d %b %Y") ]
          end
        return "#{field.presence || "That field"} isn't a number or date in #{spec[:source]}. Fields: #{result[:data].keys.join(", ")}." unless kind
        title = field.humanize
        title = "#{title} · #{result[:data][:envelope]}" if result[:data][:envelope].is_a?(String)
        { "title" => title.truncate(Ui::TITLE_LIMIT), "kind" => kind, "value" => stored, "text" => "#{title}: #{shown}" }
      end

      def self.valid_block?(block)
        KINDS.include?(block["kind"]) && Ui.str?(block["title"]) &&
          (block["kind"] == "date" ? Ui.str?(block["value"]) && block["value"].match?(/\A\d{4}-\d{2}-\d{2}\z/) : Ui.int?(block["value"]))
      end
    end

    class Breakdown
      def self.type = "breakdown"
      def self.help = "a list of amounts from a result with a list, with source"

      def self.build(spec, turn:, household:)
        result = Ui.source!(spec, turn)
        return result if result.is_a?(String)
        rows = Ui.rows_from(result)
        return rows if rows.is_a?(String)
        return "That list is empty." if rows.empty?
        { "title" => result[:tool].humanize, "rows" => rows,
          "text" => rows.map { "#{it["label"]} #{Ui.money(household, it["cents"])}#{" of #{Ui.money(household, it["of_cents"])}" if it["of_cents"]}" }.join("; ") }
      end

      def self.valid_block?(block)
        Ui.str?(block["title"]) && Ui.rows_valid?(block["rows"]) { Ui.int?(it["cents"]) && (it["of_cents"].nil? || Ui.int?(it["of_cents"])) }
      end
    end

    class BarChart < Breakdown
      def self.type = "bar_chart"
      def self.help = "the same list as bars (spent against budget when the result has one), with source"
    end

    class Progress
      def self.type = "progress"
      def self.help = "a goal's progress bar, with source from savings_goals (plus envelope) or piggy_projection"

      def self.build(spec, turn:, household:)
        result = Ui.source!(spec, turn, %w[savings_goals piggy_projection])
        return result if result.is_a?(String)
        data = result[:data]
        row =
          if result[:tool] == "piggy_projection"
            { label: data[:goal_name].presence || "Piggy bank", saved: data[:saved], target: data[:goal], due: data[:estimated_goal_date] }
          else
            goal = data[:goals].find { it[:envelope].to_s.casecmp?(spec[:envelope].to_s.strip) } or
              return "Name the envelope whose goal to show. Goals: #{data[:goals].map { it[:envelope] }.join(", ")}."
            { label: goal[:goal_name].presence || goal[:envelope], saved: goal[:saved], target: goal[:target], due: goal[:due_on], currency: goal[:currency] }
          end
        return "That goal has no target to measure against." unless row[:saved].is_a?(Amount) && row[:target].is_a?(Amount) && row[:target].cents.positive?
        { "title" => row[:label].to_s.truncate(Ui::TITLE_LIMIT), "cents" => row[:saved].cents, "of_cents" => row[:target].cents,
          "currency_code" => row[:currency],
          "due_on" => row[:due], "text" => "#{row[:label]}: #{Ui.money(household, row[:saved].cents, row[:currency])} of #{Ui.money(household, row[:target].cents, row[:currency])}" }.compact
      end

      def self.valid_block?(block)
        Ui.str?(block["title"]) && Ui.int?(block["cents"]) && Ui.int?(block["of_cents"]) && block["of_cents"].positive? &&
          (block["currency_code"].nil? || Ui.str?(block["currency_code"])) &&
          (block["due_on"].nil? || (Ui.str?(block["due_on"]) && block["due_on"].match?(/\A\d{4}-\d{2}-\d{2}\z/)))
      end

      def self.percent(block) = [ (block["cents"] * 100.0 / block["of_cents"]).round, 0 ].max
    end

    class EnvelopeCard
      def self.type = "envelope_card"
      def self.help = "one envelope's cash, budget and spending right now, with envelope"

      def self.build(spec, turn:, household:)
        envelope = Lookup.new(household).envelope(spec[:envelope]) or return "There is no envelope called #{spec[:envelope].to_s.truncate(40)}."
        spent = envelope.piggy? ? nil : Ledger::Snapshot.new(household).spent_cents(envelope)
        budget = envelope.budget? ? envelope.monthly_budget_cents : nil
        { "title" => envelope.name, "emoji" => envelope.emoji.to_s, "color" => envelope.color.to_s,
          "balance_cents" => envelope.balance_cents, "budget_cents" => budget, "spent_cents" => spent,
          "currency_code" => envelope.currency_code,
          "text" => "#{envelope.name}: #{Ui.money(household, envelope.balance_cents, envelope.currency_code)} cash" +
            (budget ? ", #{Ui.money(household, spent, envelope.currency_code)} of #{Ui.money(household, budget, envelope.currency_code)} spent this month" : "") }.compact
      end

      def self.valid_block?(block)
        Ui.str?(block["title"]) && Ui.int?(block["balance_cents"]) &&
          %w[budget_cents spent_cents].all? { block[it].nil? || Ui.int?(block[it]) } &&
          (block["currency_code"].nil? || Ui.str?(block["currency_code"])) &&
          (block["color"].nil? || block["color"].to_s.match?(/\A#\h{6}\z/))
      end
    end

    class BillsList
      def self.type = "bills_due"
      def self.help = "the bills still to pay, with source from bills_due"

      def self.build(spec, turn:, household:)
        result = Ui.source!(spec, turn, %w[bills_due])
        return result if result.is_a?(String)
        rows = Array(result[:data][:bills]).first(MAX_ROWS).filter_map do |bill|
          next unless bill[:remaining].is_a?(Amount) && bill[:remaining].cents.positive?
          { "label" => bill[:name].to_s.truncate(60), "due_on" => bill[:due].to_s, "cents" => bill[:remaining].cents, "state" => bill[:state].to_s, "currency_code" => bill[:currency] }.compact
        end
        return "Nothing is left to pay in that result." if rows.empty?
        { "title" => "Bills to pay", "rows" => rows,
          "text" => rows.map { "#{it["label"]} #{Ui.money(household, it["cents"], it["currency_code"])} due #{it["due_on"]}" }.join("; ") }
      end

      def self.valid_block?(block)
        Ui.str?(block["title"]) && Ui.rows_valid?(block["rows"]) { Ui.int?(it["cents"]) && Ui.str?(it["due_on"]) && it["due_on"].match?(/\A\d{4}-\d{2}-\d{2}\z/) && (it["currency_code"].nil? || Ui.str?(it["currency_code"])) }
      end
    end

    class ShoppingList
      STATES = %w[ticked claimed].freeze
      def self.type = "shopping_list"
      def self.help = "one shopping list's items and still-to-buy estimate, with source from shopping_lists (plus list when it has several)"

      def self.build(spec, turn:, household:)
        result = Ui.source!(spec, turn, %w[shopping_lists])
        return result if result.is_a?(String)
        lists = Array(result[:data][:lists])
        list = spec[:list].present? ? lists.find { it[:name].to_s.casecmp?(spec[:list].to_s.strip) } : (lists.first if lists.one?)
        return "Name the list to show. Lists: #{lists.map { it[:name] }.join(", ")}." unless list
        items = Array(list[:items])
        return "That list is empty." if items.empty?
        rows = items.first(MAX_ROWS).map do |item|
          { "label" => [ item[:name], item[:quantity] ].compact.join(", ").truncate(60),
            "cents" => item[:estimate].is_a?(Amount) ? item[:estimate].cents : nil,
            "state" => (item[:ticked] ? "ticked" : ("claimed" if item[:claimed])) }.compact
        end
        more = items.size - rows.size + list[:more_items].to_i
        total = list[:still_to_buy].is_a?(Amount) ? list[:still_to_buy].cents : 0
        { "title" => list[:name].to_s.truncate(Ui::TITLE_LIMIT), "rows" => rows, "more" => more.positive? ? more : nil,
          "total_cents" => total, "currency_code" => list[:estimates_currency],
          "text" => "#{list[:name]}: #{rows.map { it["label"] }.join(", ")}#{" and #{more} more" if more.positive?}. Still to buy ~#{Ui.money(household, total, list[:estimates_currency])}" }.compact
      end

      def self.valid_block?(block)
        Ui.str?(block["title"]) && Ui.int?(block["total_cents"]) && (block["more"].nil? || Ui.int?(block["more"])) &&
          (block["currency_code"].nil? || Ui.str?(block["currency_code"])) &&
          Ui.rows_valid?(block["rows"]) { (it["cents"].nil? || Ui.int?(it["cents"])) && (it["state"].nil? || STATES.include?(it["state"])) }
      end
    end
  end
end
