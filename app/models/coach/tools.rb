module Coach
  # Read-only tools (PRD §8.3). Each instance is bound to one household; ids and
  # envelopes are always resolved through it.
  module Tools
    class Base < RubyLLM::Tool
      # visible_user_ids: nil shows every member's notes; a list (household
      # background AI, Legal 5.6 Q-7) leaves out notes by anyone else.
      # user: the person asking (nil for background work) when a tool is about
      # their own settings rather than the household's records.
      def initialize(household, visible_user_ids: nil, user: nil)
        @household = household
        @visible_user_ids = visible_user_ids
        @user = user
        super()
      end

      def name = self.class.name.demodulize.underscore

      private
        def money(cents) = (cents.to_i / 100.0).round(2)

        def note_for(entry)
          return if @visible_user_ids && !@visible_user_ids.include?(entry.created_by_id)
          entry.note&.truncate(80)
        end

        def find_envelope(name)
          @household.envelopes.active.where("LOWER(name) = ?", name.to_s.strip.downcase).first ||
            @household.envelopes.active.where("name ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(name.to_s.strip)}%").first
        end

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
            { name: e.name, budget: money(e.monthly_budget_cents), spent: money(spent[e.id]) }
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
        {
          envelope: env.name,
          entries: entries.map do |e|
            { date: e.occurred_at.in_time_zone(@household.zone).to_date.iso8601, kind: e.kind,
              amount: money(e.spend&.amount_cents || e.amount_for(env)), note: note_for(e) }.compact
          end
        }
      rescue Date::Error
        { error: "Use YYYY-MM-DD for dates." }
      end
    end

    class Affordability < Base
      description "Can the household afford an amount from an envelope? Returns remaining budget, cash and projected month-end spend."
      parameter :amount, type: :number, description: "Amount in the household currency", required: true
      parameter :envelope, type: :string, description: "Envelope name", required: true

      def execute(amount:, envelope:)
        env = find_envelope(envelope) or return { error: "No envelope called #{envelope}." }
        snap = Ledger::Snapshot.new(@household)
        cents = (amount.to_f * 100).round
        spent = snap.spent_cents(env)
        days_total = ((snap.range.end - snap.range.begin) / 1.day).round
        days_gone = [ ((Time.current - snap.range.begin) / 1.day).ceil, 1 ].max
        projected = days_gone >= days_total ? spent : (spent * days_total / days_gone)
        {
          envelope: env.name, amount: money(cents), cash_in_envelope: money(env.balance_cents),
          budget_remaining: env.budget? ? money(env.monthly_budget_cents - spent) : nil,
          projected_month_end_spend: money(projected),
          affordable_from_cash: env.balance_cents >= cents,
          within_budget: env.budget? ? (spent + cents <= env.monthly_budget_cents) : nil
        }.compact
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
          {
            envelope: e.name, goal_name: e.goal_name,
            target: money(progress.target_cents), saved: money(progress.saved_cents),
            remaining: money(progress.remaining_cents), percent: progress.percent,
            due_on: progress.due_on&.iso8601, monthly: money(progress.monthly_cents),
            state: progress.state&.to_s, reached: progress.reached?
          }.compact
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
        {
          month_starting: m.month_dates.begin.iso8601,
          committed: money(m.committed_cents), paid: money(m.paid_cents),
          still_due: money(m.still_due_cents), carried_over: money(m.carried_over_cents),
          bills: (m.overdue + m.due_soon + m.later).map do |o|
            { name: o.bill.name, envelope: o.bill.envelope.name, due: o.due_on.iso8601,
              amount: money(o.amount_cents), remaining: money(o.remaining_cents), state: o.state }
          end
        }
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
        data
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
        {
          period: summary.short_label,
          cash_in: money(summary.cash_in_cents),
          spent: money(summary.spent_cents),
          saved_to_piggy: money(summary.saved_cents),
          exchange_cost: money(summary.exchange_cents),
          entries: summary.entries_count,
          top_envelopes: summary.top_envelopes.map { |top| { name: top.envelope.name, spent: money(top.spent_cents), share_pct: top.share_pct } },
          stamps_earned: summary.stamps.map(&:name),
          best_streak_days: summary.best_streak
        }
      end
    end

    ALL = [ SpendingByEnvelope, Entries, Affordability, PiggyProjection, SavingsGoals, BillsDue, Plan, MyReminders, MonthRecap ].freeze

    def self.for(household, visible_user_ids: nil, user: nil) = ALL.map { |t| t.new(household, visible_user_ids: visible_user_ids, user: user) }
  end
end
