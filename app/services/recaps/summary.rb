module Recaps
  # One month or one year of a household's book, gathered for the recap page
  # and the share card. A month is exactly the window the month summary uses
  # (Household#month_range); a year is the twelve household months named
  # January to December, so the two always agree: a year's figures are the sum
  # of its months'. Every figure reads the same live entries the table does,
  # and money stays in cents here; only the card turns it into display strings.
  class Summary
    TOP_ENVELOPES = 3

    Top = Data.define(:envelope, :spent_cents, :share_pct)
    StampLine = Data.define(:key, :emoji, :name, :awarded_at)

    attr_reader :household, :kind, :range, :at, :year

    def initialize(household, kind: :month, at: Time.current)
      @household = household
      @kind = kind.to_sym
      @at = at
      raise ArgumentError, "kind must be :month or :year" unless %i[ month year ].include?(@kind)

      @year = at.in_time_zone(household.zone).year
      @range = month? ? household.month_range(at) : year_range
    end

    def month? = kind == :month
    def year? = kind == :year

    def label
      month? ? I18n.l(range.begin.to_date, format: :month) : year.to_s
    end

    # What a link carries: month=2026-12 or year=2026.
    def short_label = month? ? range.begin.strftime("%Y-%m") : year.to_s
    def param = month? ? { month: short_label } : { year: year }
    def prev_param = month? ? { month: (range.begin.to_date << 1).strftime("%Y-%m") } : { year: year - 1 }
    def next_param
      return nil if range.end > Time.current
      month? ? { month: range.end.strftime("%Y-%m") } : { year: year + 1 }
    end

    def empty? = entries_count.zero?

    # --- Money ---------------------------------------------------------------

    def cash_in_cents = cash_ins.sum(:electronic_cents).to_i
    def cash_cents = cash_ins.sum(:cash_cents).to_i
    def exchange_cents = cash_in_cents - cash_cents
    def spent_cents = spends.sum("spends.amount_cents").to_i

    # Net cash that went into the piggy this period (moves, cash-ins, undo),
    # the same postings Ledger::Snapshot#saved_cents reads for a month.
    def saved_cents
      piggy ? household.postings.joins(:entry).where(account_type: "Envelope", account_id: piggy.id.to_s,
        entries: { occurred_at: range, kind: %w[ cash_in move settle ] }).sum(:amount_cents).to_i : 0
    end

    def forgiven_cents
      household.write_offs.joins(:entry).where(entries: { voided_at: nil, occurred_at: range }).sum(:amount_cents).to_i
    end

    # --- Counts and people ---------------------------------------------------

    def entries_count = entries.count

    def top_envelopes
      total = spent_cents
      by_id = household.envelopes.index_by(&:id)
      spent_by_envelope.sort_by { |_, cents| -cents }.first(TOP_ENVELOPES).filter_map do |id, cents|
        envelope = by_id[id] or next
        Top.new(envelope: envelope, spent_cents: cents,
          share_pct: total.positive? ? (cents * 100.0 / total).round : 0)
      end
    end

    def stamps
      @stamps ||= household.stamps.where(awarded_at: range).order(:awarded_at).filter_map do |stamp|
        definition = Gamification::Stamps.find(stamp.key) or next
        StampLine.new(key: stamp.key, emoji: definition.emoji, name: definition.name, awarded_at: stamp.awarded_at)
      end
    end

    # Longest run of consecutive local days with an entry or a cash count
    # inside the period. A recap is about the period, so it is not the streak
    # "as of now" the table shows.
    def best_streak
      @best_streak ||= begin
        best = run = 0
        previous = nil
        active_dates.each do |day|
          run = previous && day == previous + 1 ? run + 1 : 1
          best = [ best, run ].max
          previous = day
        end
        best
      end
    end

    # --- The piggy ------------------------------------------------------------

    def piggy = household.piggy
    def piggy_balance_cents = piggy&.balance_cents.to_i
    def piggy_goal_cents = piggy&.goal_cents.to_i

    def piggy_pct
      return 0 unless piggy && piggy.goal_cents.positive?
      [ [ piggy.balance_cents.to_f / piggy.goal_cents, 1.0 ].min, 0 ].max
    end

    # --- Shares (the safe half of the share card) ----------------------------

    def budgeted_cents
      return 0 unless month?
      household.envelopes.active.where(currency_code: household.currency_code).reject(&:piggy?).sum(&:monthly_budget_cents)
    end

    # Month: spent against the month's budgets. Year: spent against what came in.
    def spent_share
      base = month? ? budgeted_cents : cash_in_cents
      base.positive? ? (spent_cents * 100.0 / base).round : 0
    end

    def saved_share
      cash_in_cents.positive? ? (saved_cents * 100.0 / cash_in_cents).round : 0
    end

    # The share card's payload. Amounts and the household name are opt-in;
    # with both off it carries only percentages, counts and envelope names.
    def card(amounts: false, name: false)
      tops = top_envelopes.map do |top|
        row = { name: top.envelope.label, share: top.share_pct }
        row[:spent] = household.format_money(top.spent_cents) if amounts
        row
      end
      data = {
        period: short_label, label: label, kind: kind.to_s,
        entries: entries_count,
        stamps: stamps.map { |stamp| { emoji: stamp.emoji, name: stamp.name } },
        streak: best_streak,
        top: tops,
        spent_share: spent_share,
        saved_share: saved_share,
        piggy_progress: (piggy_pct * 100).round
      }
      if amounts
        data.merge!(
          cash_in: household.format_money(cash_in_cents),
          spent: household.format_money(spent_cents),
          saved: household.format_money(saved_cents),
          exchange: household.format_money(exchange_cents)
        )
      end
      data[:household] = household.name if name
      data
    end

    private
      def entries = household.entries.live.where(occurred_at: range)

      # Same live-entry rule as Ledger::Snapshot, so a month's money figures
      # equal the month summary's to the cent. Every figure is in the home
      # currency: money in another currency is never added in (a spend is in
      # its budget envelope's currency).
      def spends
        @spends ||= household.spends.joins(:entry, :budget_envelope)
          .where(entries: { voided_at: nil, occurred_at: range }, envelopes: { currency_code: household.currency_code })
      end

      # Only cash-ins wholly in the home currency, so money in, cash and the
      # exchange cost stay comparable.
      def cash_ins
        @cash_ins ||= household.cash_ins.joins(:entry).where(entries: { voided_at: nil, occurred_at: range })
          .where(currency_code: household.currency_code, electronic_currency_code: household.currency_code)
      end

      def spent_by_envelope = @spent_by_envelope ||= spends.group(:budget_envelope_id).sum("spends.amount_cents")

      # January's household month through December's, which tile a year.
      def year_range
        zone = household.zone
        first = household.month_range(zone.local(year, 1, household.month_start_day) + 1.hour).begin
        last = household.month_range(zone.local(year, 12, household.month_start_day) + 1.hour).end
        first...last
      end

      # Local dates in the period with an entry or a cash count, ascending.
      def active_dates
        @active_dates ||= begin
          tz = ActiveRecord::Base.connection.quote(household.time_zone)
          sql = <<~SQL
            SELECT DISTINCT (occurred_at AT TIME ZONE 'UTC' AT TIME ZONE #{tz})::date AS day FROM entries
              WHERE household_id = #{household.id.to_i} AND occurred_at >= #{ActiveRecord::Base.connection.quote(range.begin)}
                AND occurred_at < #{ActiveRecord::Base.connection.quote(range.end)}
            UNION
            SELECT DISTINCT (created_at AT TIME ZONE 'UTC' AT TIME ZONE #{tz})::date AS day FROM cash_counts
              WHERE household_id = #{household.id.to_i} AND created_at >= #{ActiveRecord::Base.connection.quote(range.begin)}
                AND created_at < #{ActiveRecord::Base.connection.quote(range.end)}
            ORDER BY day
          SQL
          ActiveRecord::Base.connection.select_values(sql).map(&:to_date)
        end
      end
  end
end
