module Coach
  # Compact, household-only JSON for the model (PRD §8.1). No emails, no user
  # ids, first names only. Everything is loaded through the household.
  #
  # visible_user_ids (household background AI only, Legal 5.6 Q-7): people
  # outside the list (members without AI consent, former members) appear as
  # "another member" and their notes are left out. Amounts and envelopes stay,
  # so the summary still adds up. nil (interactive) shows everyone.
  #
  # Currencies: a household on one currency gets exactly the rows it always
  # did. Once it keeps a second currency every amount row carries its
  # currency code, and the totals (exchange cost) are home currency only.
  class Context
    NOTE_LIMIT = 80
    ANOTHER_MEMBER = "another member".freeze

    def initialize(household, visible_user_ids: nil)
      @household = household
      @visible_user_ids = visible_user_ids
      @snapshot = Ledger::Snapshot.new(household)
    end

    def to_h
      {
        household: @household.name,
        currency: currency,
        today: @household.today.iso8601,
        month_starts: @snapshot.range.begin.to_date.iso8601,
        members: members,
        envelopes: envelopes,
        ious: ious,
        exchange_cost: exchange_cost,
        recent_entries: recent_entries,
        cash_count_discrepancies: discrepancies
      }
    end

    def to_json(*) = to_h.to_json

    private
      def money(cents) = (cents.to_i / 100.0).round(2)

      def multi? = @multi.nil? ? (@multi = @snapshot.multi_currency?) : @multi

      # Adds the currency code to a row only for a multi-currency household.
      def tag(row, code) = multi? ? row.merge(currency: code.presence || @household.currency_code) : row

      def currency
        home = { code: @household.currency_code, symbol: @household.currency_symbol }
        return home unless multi?
        home.merge(others: @snapshot.currency_codes.drop(1).map { |code| { code: code, symbol: @household.symbol_for(code) } },
          totals_are_in: @household.currency_code)
      end

      def visible?(user_id) = @visible_user_ids.nil? || @visible_user_ids.include?(user_id)

      def members
        @household.users.order(:id).map { |u| visible?(u.id) ? u.display_name : ANOTHER_MEMBER }
      end

      def envelopes
        @snapshot.envelopes.map do |e|
          progress = e.goal? ? Goals::Progress.new(e, today: @household.today) : nil
          tag({
            name: e.name, kind: e.kind, balance: money(e.balance_cents),
            monthly_budget: e.budget? ? money(e.monthly_budget_cents) : nil,
            spent_this_month: e.piggy? ? nil : money(@snapshot.spent_cents(e)),
            goal: progress ? money(e.goal_cents) : nil,
            goal_name: progress ? e.goal_name : nil,
            goal_due_on: progress&.due_on&.iso8601,
            goal_percent: progress&.percent,
            goal_state: progress&.state&.to_s
          }.compact, e.currency_code)
        end
      end

      def ious
        @snapshot.ious.map do |i|
          debtor = @snapshot.envelope(i.debtor_id)
          tag({ owes: debtor.name, to: @snapshot.envelope(i.creditor_id).name, amount: money(i.amount_cents) }, debtor.currency_code)
        end
      end

      def exchange_cost
        months = (0..3).map do |back|
          range = @household.month_range(@snapshot.range.begin - back.months + 1.day)
          { month_starting: range.begin.to_date.iso8601, cost: money(@snapshot.exchange_cost_for(range)) }
        end
        { this_month: months.first[:cost], last_3_months: months.drop(1) }
      end

      def recent_entries
        names = @household.envelopes.pluck(:id, :name).to_h
        @household.entries.live.where(occurred_at: 60.days.ago..)
          .includes(:postings, :spend, :exchange, :created_by, cash_in: :funding_source).newest_first.limit(300).map do |entry|
            row = { date: entry.occurred_at.in_time_zone(@household.zone).to_date.iso8601, kind: entry.kind, by: visible?(entry.created_by_id) ? entry.created_by.display_name : ANOTHER_MEMBER }
            case entry.kind
            when "spend"
              row.merge!(amount: money(entry.spend.amount_cents), envelope: names[entry.spend.budget_envelope_id])
              row[:paid_with_cash_from] = names[entry.spend.cash_envelope_id] if entry.spend.borrowed?
              row = tag(row, entry.envelope_postings.first&.currency_code)
            when "cash_in"
              row.merge!(cash: money(entry.cash_in.cash_cents), electronic: money(entry.cash_in.electronic_cents),
                source: entry.cash_in.funding_source.name)
              row.merge!(cash_currency: entry.cash_in.currency_code, electronic_currency: entry.cash_in.electronic_currency_code) if multi?
            when "exchange"
              x = entry.exchange
              row.merge!(from: names[x.from_envelope_id], to: names[x.to_envelope_id],
                gave: money(x.from_cents + x.fee_cents), gave_currency: x.from_currency_code,
                got: money(x.to_cents), got_currency: x.to_currency_code)
            else
              from = entry.envelope_postings.find { |p| p.amount_cents.negative? }
              to = entry.envelope_postings.find { |p| p.amount_cents.positive? }
              row[:amount] = money((from || to)&.amount_cents.to_i.abs)
              row[:from] = names[from.envelope_id] if from
              row[:to] = names[to.envelope_id] if to
              row = tag(row, (from || to)&.currency_code)
            end
            row[:note] = entry.note.truncate(NOTE_LIMIT) if entry.note.present? && visible?(entry.created_by_id)
            row
          end
      end

      def discrepancies
        @household.cash_counts.discrepancies.includes(:envelope).order(created_at: :desc).limit(3).map do |c|
          tag({ date: c.created_at.in_time_zone(@household.zone).to_date.iso8601, envelope: c.envelope.name,
            expected: money(c.expected_cents), counted: money(c.counted_cents), reason: CashCount::REASONS[c.reason] }, c.envelope.currency_code)
        end
      end
  end
end
