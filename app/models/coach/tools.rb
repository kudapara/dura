module Coach
  # The coach's tools (PRD §8.3, §8.7). Each instance is bound to one
  # household; ids and envelopes are always resolved through it.
  #
  #   read tools   query the household. In a chat (a Coach::Turn is given)
  #                each result is kept server side under a ref the model can
  #                point a UI block at.
  #   show         asks for a UI block (Coach::Ui) built from one of those
  #                results: the model picks the component, never the numbers.
  #   propose_*    one per Coach::Proposals type: drafts a change into the
  #                turn. Nothing is written; the person confirms the card.
  #
  # Background work (the weekly check-in) gets the read tools only, and not
  # the shopping lists (a chat-only read tool).
  module Tools
    class Base < RubyLLM::Tool
      # visible_user_ids: nil shows every member's notes; a list (household
      # background AI, Legal 5.6 Q-7) leaves out notes by anyone else.
      # user: the person asking (nil for background work) when a tool is about
      # their own settings rather than the household's records.
      # turn: the chat reply being built (nil outside a chat).
      def initialize(household, visible_user_ids: nil, user: nil, turn: nil)
        @household = household
        @visible_user_ids = visible_user_ids
        @user = user
        @turn = turn
        super()
      end

      def name = self.class.name.demodulize.underscore

      # Keeps a successful result for UI blocks and tells the model its ref.
      def call(...)
        result = super
        return result unless @turn && result.is_a?(Hash) && !result.key?(:error) && self.class.recorded?
        result.merge(ref: @turn.record(name, result))
      end

      def self.recorded? = true

      private
        def money(cents) = Amount.new(cents)

        # A household on one currency gets the rows it always did; with a
        # second currency each amount row says which currency it is in, and
        # totals say they are home currency only. Amounts never add across.
        def multi? = @multi.nil? ? (@multi = @household.multi_currency?) : @multi
        def tag(row, code) = multi? ? row.merge(currency: code.presence || @household.currency_code) : row
        def home_only(data) = multi? ? data.merge(totals_currency: @household.currency_code) : data

        def note_for(entry)
          return if @visible_user_ids && !@visible_user_ids.include?(entry.created_by_id)
          entry.note&.truncate(80)
        end

        def find_envelope(name) = Lookup.new(@household).envelope(name)

        def month_range(month)
          return @household.month_range if month.blank?
          date = Date.strptime(month.to_s, "%Y-%m")
          @household.month_range(@household.zone.local(date.year, date.month, @household.month_start_day) + 1.hour)
        rescue Date::Error
          nil
        end
    end

    class SpendingByEnvelope < Base
      description "Budget vs spent for every envelope in a month."
      parameter :month, type: :string, description: "Month as YYYY-MM. Omit for the current month.", required: false

      def execute(month: nil)
        range = month_range(month) or return { error: "Use YYYY-MM for month." }
        spent = @household.spends.joins(:entry).where(entries: { voided_at: nil, occurred_at: range }).group(:budget_envelope_id).sum(:amount_cents)
        {
          month_starting: range.begin.to_date.iso8601,
          envelopes: @household.envelopes.active.ordered.reject(&:piggy?).map do |e|
            tag({ name: e.name, budget: money(e.monthly_budget_cents), spent: money(spent[e.id]) }, e.currency_code)
          end
        }
      end
    end

    class Entries < Base
      description "List spends and cash movements for one envelope between two dates."
      parameter :envelope, type: :string, description: "Envelope name", required: true
      parameter :from, type: :string, description: "Start date YYYY-MM-DD", required: false
      parameter :to, type: :string, description: "End date YYYY-MM-DD", required: false

      def execute(envelope:, from: nil, to: nil)
        env = find_envelope(envelope) or return { error: "No envelope called #{envelope}." }
        start = from.present? ? Date.iso8601(from) : @household.today - 30
        finish = to.present? ? Date.iso8601(to) : @household.today
        range = @household.zone.local(start.year, start.month, start.day)..@household.zone.local(finish.year, finish.month, finish.day).end_of_day
        entries = @household.entries_touching(env).live.where(occurred_at: range)
          .includes(:postings, :spend).newest_first.limit(100)
        tag({
          envelope: env.name,
          entries: entries.map do |e|
            { date: e.occurred_at.in_time_zone(@household.zone).to_date.iso8601, kind: e.kind,
              amount: money(e.spend&.amount_cents || e.amount_for(env)), note: note_for(e) }.compact
          end
        }, env.currency_code)
      rescue Date::Error
        { error: "Use YYYY-MM-DD for dates." }
      end
    end

    class Affordability < Base
      description "Can the household afford an amount from an envelope? Returns remaining budget, cash and projected month-end spend."
      parameter :amount, type: :number, description: "Amount in the envelope's currency (the household currency unless the envelope keeps another)", required: true
      parameter :envelope, type: :string, description: "Envelope name", required: true

      def execute(amount:, envelope:)
        env = find_envelope(envelope) or return { error: "No envelope called #{envelope}." }
        snap = Ledger::Snapshot.new(@household)
        cents = (amount.to_f * 100).round
        spent = snap.spent_cents(env)
        days_total = ((snap.range.end - snap.range.begin) / 1.day).round
        days_gone = [ ((Time.current - snap.range.begin) / 1.day).ceil, 1 ].max
        projected = days_gone >= days_total ? spent : (spent * days_total / days_gone)
        tag({
          envelope: env.name, amount: money(cents), cash_in_envelope: money(env.balance_cents),
          budget_remaining: env.budget? ? money(env.monthly_budget_cents - spent) : nil,
          projected_month_end_spend: money(projected),
          affordable_from_cash: env.balance_cents >= cents,
          within_budget: env.budget? ? (spent + cents <= env.monthly_budget_cents) : nil
        }.compact, env.currency_code)
      end
    end

    class PiggyProjection < Base
      description "Estimate when the piggy bank reaches its goal from the average monthly feed."

      def execute
        piggy = @household.piggy or return { error: "No piggy bank." }
        since = 90.days.ago
        # Loan payouts and repayments aren't saving (N1): leave them out.
        fed = @household.postings.joins(:entry).where(account_type: "Envelope", account_id: piggy.id.to_s, entries: { occurred_at: since.. })
          .where.not(entries: { kind: "loan" }).sum(:amount_cents)
        first = @household.entries.minimum(:occurred_at) || Time.current
        months = [ [ (Time.current - [ first, since ].max) / 30.days, 1 ].max, 3 ].min
        monthly = (fed / months).round
        remaining = [ piggy.goal_cents - piggy.balance_cents, 0 ].max
        eta = monthly.positive? && remaining.positive? ? (@household.today + (remaining.to_f / monthly * 30).ceil) : nil
        {
          goal_name: piggy.goal_name, goal: money(piggy.goal_cents), saved: money(piggy.balance_cents),
          average_monthly_feed: money(monthly), estimated_goal_date: eta&.iso8601,
          reached: piggy.goal_cents.positive? && remaining.zero?
        }.compact
      end
    end

    class SavingsGoals < Base
      description "Every envelope's savings goal: target, saved, percent, the monthly amount to land on the date, and ahead or behind."

      def execute
        goals = @household.envelopes.active.select(&:goal?).map do |e|
          progress = Goals::Progress.new(e, today: @household.today)
          tag({
            envelope: e.name, goal_name: e.goal_name,
            target: money(progress.target_cents), saved: money(progress.saved_cents),
            remaining: money(progress.remaining_cents), percent: progress.percent,
            due_on: progress.due_on&.iso8601, monthly: money(progress.monthly_cents),
            state: progress.state&.to_s, reached: progress.reached?
          }.compact, e.currency_code)
        end
        { today: @household.today.iso8601, goals: goals }
      end
    end

    class BillsDue < Base
      description "Bills the household has committed to pay: this month's committed, paid and still due, plus each unpaid bill's next due date and envelope."
      parameter :month, type: :string, description: "Month as YYYY-MM. Omit for the current month.", required: false

      def execute(month: nil)
        range = month_range(month) or return { error: "Use YYYY-MM for month." }
        m = Bills::Month.new(@household, at: range.begin + 1.hour).prepare!
        home_only({
          month_starting: m.month_dates.begin.iso8601,
          committed: money(m.committed_cents), paid: money(m.paid_cents),
          still_due: money(m.still_due_cents), carried_over: money(m.carried_over_cents),
          bills: (m.overdue + m.due_soon + m.later).map do |o|
            tag({ name: o.bill.name, envelope: o.bill.envelope.name, due: o.due_on.iso8601,
              amount: money(o.amount_cents), remaining: money(o.remaining_cents), state: o.state }, o.bill.currency_code)
          end
        })
      end
    end

    class Plan < Base
      description "This month's plan: expected income, bills still due, what is left after commitments, warnings, and (when an amount is given) a suggested payday split."
      parameter :amount, type: :number, description: "Cash that just arrived, to suggest a split for.", required: false

      def execute(amount: nil)
        month = Planning::Month.new(@household).prepare!
        data = {
          month_starting: month.month_dates.begin.iso8601,
          expected_income: money(month.expected_cents), received: money(month.received_cents),
          still_expected: money(month.still_expected_cents), bills_still_due: money(month.bills_due_cents),
          left_after_commitments: money(month.left_after_commitments_cents),
          plan_not_balance: true, warnings: month.warnings.map { |w| w[:message] }
        }
        if amount.present?
          plan = Planning::Payday.new(@household, cash_cents: (amount.to_f * 100).round).call
          data[:payday_plan] = {
            payday_on: plan[:payday_on].iso8601,
            lines: plan[:lines].map { |l| { envelope: l.name, amount: money(l.amount_cents), reason: l.reason.to_s } },
            unallocated: money(plan[:unallocated_cents])
          }
        end
        home_only(data)
      end
    end

    class MyReminders < Base
      description "The person's bill reminder settings and this household's calendar feed status. Never returns the calendar URL itself."

      def execute
        return { error: "No person is asking." } unless @user
        membership = @household.memberships.find_by(user_id: @user.id)
        {
          reminders: { enabled: @user.bill_reminders_subscribed?, days_before: @user.bill_reminder_days_before,
                       at: @user.bill_reminder_at, push_devices: @user.web_push_subscriptions.count },
          calendar_feed: membership ? { active: membership.calendar_feed_active?, show_amounts: membership.calendar_show_amounts } : nil
        }
      end
    end

    class MyNotifications < Base
      description "What Dura may send to the person's phone: each category's switch, quiet hours, lock screen amounts, and the level for each household and savings group. Account and security notices are always sent."

      def execute
        return { error: "No person is asking." } unless @user
        ::Notifications::Settings.new(@user).to_h
      end
    end

    # The recap page's numbers as a tool: one month or one year at a glance.
    class MonthRecap < Base
      description "The month or year in review: money in, spent and saved, top envelopes, stamps earned and the best streak."
      parameter :month, type: :string, description: "A month as YYYY-MM, or a year as YYYY. Omit for this month.", required: false

      def execute(month: nil)
        kind = :month
        at = Time.current
        if month.present?
          if month.to_s.match?(/\A\d{4}\z/)
            kind = :year
            at = @household.zone.local(month.to_i, 6, 1)
          elsif (range = month_range(month))
            at = range.begin + 1.hour
          else
            return { error: "Use YYYY-MM for a month or YYYY for a year." }
          end
        end
        summary = Recaps::Summary.new(@household, kind: kind, at: at)
        home_only({
          period: summary.short_label,
          cash_in: money(summary.cash_in_cents),
          spent: money(summary.spent_cents),
          saved_to_piggy: money(summary.saved_cents),
          exchange_cost: money(summary.exchange_cents),
          entries: summary.entries_count,
          top_envelopes: summary.top_envelopes.map { |top| { name: top.envelope.name, spent: money(top.spent_cents), share_pct: top.share_pct } },
          stamps_earned: summary.stamps.map(&:name),
          best_streak_days: summary.best_streak
        })
      end
    end

    # The household's open shopping lists, as the list page shows them: what
    # is on each (claimed and ticked as yes/no, never who), the "still to buy"
    # estimate and what is left in the linked envelope. Chat only (Tools.for):
    # the weekly check-in doesn't read lists. Estimates are in the household
    # currency and the envelope's figures in its own: never added together.
    class ShoppingLists < Base
      MAX_LISTS = 5
      MAX_ITEMS = 40

      description "The household's open shopping lists: each item (quantity, aisle, estimate, claimed, ticked), the still-to-buy estimate and what is left in the list's envelope. Estimates are guides, never quotes."
      parameter :list, type: :string, description: "A list's name, to see just that one. Omit for all open lists.", required: false

      def execute(list: nil)
        lists = @household.grocery_lists.active.includes(:envelope).ordered
        if list.present?
          lists = lists.where("name ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(list.to_s.strip)}%")
          return { error: "There is no shopping list called #{list.to_s.truncate(40)}." } unless lists.exists?
        end
        snapshot = Ledger::Snapshot.new(@household)
        { lists: lists.limit(MAX_LISTS).map { list_row(Groceries::Summary.new(it, snapshot: snapshot)) } }
      end

      private
        def list_row(summary)
          items = summary.open_items
          row = {
            name: summary.list.name,
            items: items.first(MAX_ITEMS).map do |item|
              { name: item.name, quantity: item.quantity, aisle: item.aisle_label,
                estimate: item.estimate? ? money(item.estimate_cents) : nil,
                claimed: item.claimed?, ticked: item.ticked? }.compact
            end,
            more_items: items.size > MAX_ITEMS ? items.size - MAX_ITEMS : nil,
            still_to_buy: money(summary.still_to_buy_cents),
            items_without_estimate: summary.unestimated_count,
            estimates_currency: (@household.currency_code if multi?),
            estimate_over_cash: summary.over_cash?, estimate_over_budget: summary.over_budget?
          }
          if (envelope = summary.envelope)
            row[:envelope] = tag({ name: envelope.name, cash_left: money(summary.cash_left_cents),
              budget_left: summary.budget_left_cents.nil? ? nil : money(summary.budget_left_cents) }.compact, envelope.currency_code)
          end
          row.compact
        end
    end

    # What the household buys, item by item (Catalogue::Stats): the biggest
    # items, what is due, nice-to-haves and the savings Dura can see. Every
    # figure is from the household's own purchase lines, and the result says
    # what share of the spend those lines cover, so advice never claims more.
    # In the chat and the weekly check-in (Privacy Notice 1.6, section 5).
    class WhatWeBuy < Base
      TOP = 15

      description "What the household buys item by item, from its receipts and shopping lists: the items it spends most on " \
        "(times bought, usual price, cost a month, how often), what is due to be bought again, nice-to-haves, and where it " \
        "could save (a cheaper shop it already uses, a bigger pack, prices that rose). Always tell the person the itemised_share: " \
        "the figures cover only that part of the spending."

      def execute
        stats = Catalogue::Stats.new(@household)
        return { items: [], note: "Nothing is itemised yet. Scanning a receipt or finishing a shopping list starts it." } unless stats.any?
        range = (stats.today - 89)..stats.today
        cover = stats.coverage(range)
        home_only({
          last_90_days: { itemised_share_percent: cover.share && (cover.share * 100).round, spent: money(cover.spent_cents), itemised: money(cover.itemised_cents) },
          top_items: stats.products.select { it.times_in(range).positive? }.sort_by { -it.total_cents(range) }.first(TOP).map { item_row(it, range) },
          due_now: stats.due.first(TOP).map { tag({ name: it.stats.product.name, due_on: it.stats.due_on.iso8601, usual_price: money(it.estimate_cents) }, it.stats.currency_code) },
          nice_to_haves: stats.nice_to_haves.first(TOP).map { tag({ name: it.product.name, a_month: money(it.monthly_cents), guessed: it.necessity_suggested? }, it.currency_code) },
          cheaper_shops: stats.savings("shop").first(5).map { |row, s| tag({ name: row.product.name, usual_shop: s.detail[:usual].merchant, cheaper_shop: s.detail[:cheapest].merchant, saving_a_month: money(s.monthly_cents) }, row.currency_code) },
          bigger_packs: stats.savings("pack").first(5).map { |row, s| tag({ name: row.product.name, usual_size: s.detail[:usual], bigger_size: s.detail[:bigger], saving_a_month: money(s.monthly_cents) }, row.currency_code) },
          price_rises: stats.savings("rise").first(5).map { |row, s| tag({ name: row.product.name, rise_percent: (s.detail[:change] * 100).round, costs_a_month: money(s.monthly_cents) }, row.currency_code) }
        })
      end

      private
        def item_row(stats, range)
          tag({ name: stats.product.name, times: stats.times_in(range), spent: money(stats.total_cents(range)),
            usual_price: money(stats.typical_cents), a_month: money(stats.monthly_cents), rhythm: stats.rhythm,
            every_days: stats.gap_days, need_or_nice: stats.necessity }.compact, stats.currency_code)
        end
    end

    # One item's purchases: for "how much do we spend on bread" and "where
    # is sugar cheapest". The item is found by name in the household's own
    # catalogue; shops and prices are the household's own receipts.
    class ItemPurchases < Base
      MAX_LINES = 25

      description "One item the household buys: how often, what it usually costs, its price at each shop, how the price has moved, " \
        "and its recent purchases. Use what_we_buy first to see the item names."
      parameter :item, type: :string, description: "The item's name, as in what_we_buy (e.g. Bread)", required: true

      def execute(item:)
        clean = item.to_s.strip
        products = @household.products
        product = products.find_by("LOWER(name) = ?", clean.downcase) || products.find_by(key: Catalogue::Naming.key(clean)) ||
          products.where("name ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(clean)}%").order(:id).first
        return { error: "The household has not bought anything called #{clean.truncate(40)}. Call what_we_buy for the names." } unless product
        stats = Catalogue::Stats.new(@household).for(product).first
        return { item: product.name, note: "Every purchase of this was undone." } unless stats
        tag({
          item: product.name, aisle: product.aisle_label, times_bought: stats.times, rhythm: stats.rhythm, every_days: stats.gap_days,
          last_bought: stats.last_on.iso8601, next_due: stats.due_on&.iso8601, usual_price: money(stats.typical_cents),
          a_month: money(stats.monthly_cents), spent_in_all: money(stats.total_cents), need_or_nice: stats.necessity,
          price_change_percent: stats.price_change && (stats.price_change * 100).round,
          shops: stats.shops.map { { shop: it.merchant, usual_price: money(it.unit_cents), times: it.times } },
          purchases: stats.lines.last(MAX_LINES).reverse.map do |line|
            { date: line.purchased_on.iso8601, shop: line.merchant, amount: money(line.amount_cents), quantity: line.quantity&.to_f,
              size: line.size, price_is_a_share_of_the_spend: (true if line.estimated) }.compact
          end
        }.compact, stats.currency_code)
      end
    end

    # Asks for one UI block in the answer. Every value in it comes from the
    # server: a ref to an earlier tool result, or an envelope's live record.
    class Show < Base
      description "Add a small visual block under your answer, built from a tool result you already have. " \
        "Components: #{Coach::Ui.component_help}. Use at most #{Coach::Turn::MAX_BLOCKS}, only when they help. " \
        "You choose the component and the source; the numbers always come from the tool result."
      parameter :component, description: "One of: #{Coach::Ui.component_names.join(", ")}", required: true
      parameter :source, description: "The ref of the tool result to show (e.g. r1). Not needed for envelope_card.", required: false
      parameter :field, description: "figure only: the name of the number in that result to show (e.g. budget_remaining)", required: false
      parameter :envelope, description: "envelope_card and progress: the envelope's name", required: false
      parameter :list, description: "shopping_list: the list's name, when the result has more than one", required: false
      parameter :title, description: "Optional short heading, words only (no numbers)", required: false

      def self.recorded? = false

      def execute(component:, source: nil, field: nil, envelope: nil, list: nil, title: nil)
        return { error: "Blocks only work in a chat." } unless @turn
        block, error = Coach::Ui.build({ component: component, source: source, field: field, envelope: envelope, list: list, title: title },
          turn: @turn, household: @household)
        return { error: error } if error
        if (full = @turn.add_block(block))
          return { error: full }
        end
        { shown: block["type"] }
      end
    end

    # Drafts one change of a Coach::Proposals type. Each type gets its own
    # tool (propose_spend, propose_move, ...) built from its declaration.
    class Propose < Base
      class << self
        attr_reader :type

        def for_type(type)
          Class.new(self) do
            @type = type
            description type.tool_description
            type.tool_params.each { |param_name, options| parameter(param_name, **options) }
          end
        end

        def recorded? = false
      end

      def name = self.class.type.tool_name

      def execute(**args)
        return { error: "Changes can only be drafted in a chat with the person." } unless @turn && @user
        line = self.class.type.from_tool(args.symbolize_keys, household: @household, user: @user)
        return { error: line } if line.is_a?(String)
        return { error: line.errors.full_messages.to_sentence } if line.invalid?
        if (problem = @turn.add_line(line))
          return { error: problem }
        end
        { drafted: line.summary, note: line.tool_note,
          status: "Not done yet. The person sees a card with this change and must tap Confirm. Tell them to check it." }.compact
      end
    end

    ALL = [ SpendingByEnvelope, Entries, Affordability, PiggyProjection, SavingsGoals, BillsDue, Plan, MyReminders, MyNotifications, MonthRecap, WhatWeBuy, ItemPurchases ].freeze

    def self.proposal_tools = @proposal_tools ||= Coach::Proposals.types.map { Propose.for_type(it) }

    def self.for(household, visible_user_ids: nil, user: nil, turn: nil)
      tools = ALL.map { |t| t.new(household, visible_user_ids: visible_user_ids, user: user, turn: turn) }
      return tools unless turn && user
      tools + [ ShoppingLists.new(household, user: user, turn: turn), Show.new(household, user: user, turn: turn) ] +
        proposal_tools.map { it.new(household, user: user, turn: turn) }
    end
  end
end
