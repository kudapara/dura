module Debts
  # The payoff simulation behind "Paying off debt". Pure Ruby: no database, no
  # clock, no floats. Give it the debts, a strategy and the extra each month;
  # it says when each one is paid and what the interest comes to.
  #
  # Every month, in this order:
  #
  #   1. interest: an outside debt grows by its APR / 12 on the balance it has
  #      then, rounded half up to the cent (BigDecimal). A Dura loan's interest
  #      was fixed when it was agreed (flat, Loan), so its balance never grows
  #      and paying it early saves no interest, only time;
  #   2. minimums: each debt gets its own minimum (a Dura loan: its next agreed
  #      instalment), never more than it owes;
  #   3. the rest of the monthly budget goes to the first debt in the order
  #      that still owes anything, then the next. The budget is the starting
  #      minimums plus the extra, and it stays the same: when a debt is paid
  #      off, its payment rolls into the next one.
  #
  # Order: highest_interest puts the highest APR first (a Dura loan counts as
  # 0%, since paying it early saves nothing), smallest_balance the smallest
  # balance first; ties keep the order given.
  #
  # A debt whose minimum doesn't cover its first month's interest never gets
  # paid off at that minimum: it is "stuck", left out of the budget and the
  # date, and the page says so. Nothing runs past max_months.
  #
  # The comparison ("N months sooner, X less interest") is against minimums
  # only: every debt paying just its own minimum, with no extra and nothing
  # rolled over.
  class Plan
    STRATEGIES = %w[highest_interest smallest_balance].freeze
    MAX_MONTHS = 600 # 50 years

    # schedule: a Dura loan's instalments still owed, oldest first, one a
    # month (nil for an outside debt). source: :external or :dura_loan.
    Item = Data.define(:key, :name, :balance_cents, :annual_rate_bps, :minimum_cents, :schedule, :source, :record) do
      def initialize(key:, name:, balance_cents:, annual_rate_bps: 0, minimum_cents: 0, schedule: nil, source: :external, record: nil)
        super
      end

      def flat? = !schedule.nil?
      # Interest that paying early can save: none on a flat Dura loan.
      def effective_rate_bps = flat? ? 0 : annual_rate_bps
      def first_payment_cents = flat? ? schedule.first.to_i : minimum_cents
    end

    # payoff_month: 1 = the plan's first month; nil when stuck or not paid
    # within max_months.
    Row = Data.define(:item, :position, :payoff_month, :payoff_on, :interest_cents, :stuck, :first_interest_cents) do
      def paid_off? = !payoff_month.nil?
      def stuck? = stuck
    end

    Outcome = Data.define(:months, :interest_cents, :payoff_months, :interest_by_key, :timeline, :capped)

    # One month's interest on a balance at an annual rate in basis points,
    # rounded half up to the cent: balance x rate / 10_000 / 12.
    def self.monthly_interest(balance_cents, annual_rate_bps)
      return 0 if annual_rate_bps.to_i.zero? || balance_cents.to_i <= 0
      (BigDecimal(balance_cents) * annual_rate_bps / 120_000).round(0, half: :up).to_i
    end

    attr_reader :items, :strategy, :extra_cents, :start_on, :max_months

    def initialize(items, strategy:, extra_cents: 0, start_on:, max_months: MAX_MONTHS)
      raise ArgumentError, "unknown strategy #{strategy.inspect}" unless STRATEGIES.include?(strategy.to_s)
      raise ArgumentError, "extra_cents must be a whole number of cents, 0 or more" unless extra_cents.is_a?(Integer) && extra_cents >= 0
      @items = items.select { it.balance_cents.to_i.positive? }
      @strategy = strategy.to_s
      @extra_cents = extra_cents
      @start_on = start_on.to_date.beginning_of_month
      @max_months = max_months
    end

    # --- What the page shows --------------------------------------------------

    def empty? = items.empty?

    # Debts in the order the plan pays them; stuck ones last, in input order.
    def rows
      @rows ||= begin
        payable = ordered_items.map.with_index(1) do |item, position|
          month = outcome.payoff_months[item.key]
          Row.new(item: item, position: position, payoff_month: month, payoff_on: month && month_on(month),
            interest_cents: outcome.interest_by_key[item.key].to_i, stuck: false,
            first_interest_cents: self.class.monthly_interest(item.balance_cents, item.effective_rate_bps))
        end
        stuck = stuck_items.map do |item|
          Row.new(item: item, position: nil, payoff_month: nil, payoff_on: nil, interest_cents: 0, stuck: true,
            first_interest_cents: self.class.monthly_interest(item.balance_cents, item.effective_rate_bps))
        end
        payable + stuck
      end
    end

    def stuck_rows = rows.select(&:stuck?)
    def payable? = ordered_items.any?

    # Months until every payable debt is paid: 0 with nothing to pay, nil when
    # something is still owed after max_months.
    def months = outcome.months
    def capped? = outcome.capped

    # The month the last payment is made ("Debt-free by March 2028").
    def debt_free_on = months&.positive? ? month_on(months) : nil

    def interest_cents = outcome.interest_cents

    # What goes to debt each month: the payable debts' minimums plus the extra.
    def monthly_budget_cents = ordered_items.sum(&:first_payment_cents) + extra_cents
    def minimums_cents = ordered_items.sum(&:first_payment_cents)

    # The balances left at the end of each month, { key => cents } per month.
    def timeline = outcome.timeline

    # --- Against minimums only -------------------------------------------------

    def baseline = @baseline ||= simulate(rollover: false, extra: 0)

    def baseline_months = baseline.months
    def baseline_interest_cents = baseline.interest_cents
    def baseline_capped? = baseline.capped

    # nil when either side never finishes within max_months.
    def months_sooner
      return nil if months.nil? || baseline.months.nil?
      baseline.months - months
    end

    def interest_saved_cents
      return nil if months.nil? || baseline.months.nil?
      baseline.interest_cents - interest_cents
    end

    def month_on(month) = start_on.advance(months: month - 1)

    private
      def outcome = @outcome ||= simulate(rollover: true, extra: extra_cents)

      # Stuck: the minimum is no more than the first month's interest, so the
      # balance never comes down. A Dura loan's instalments always do.
      def stuck?(item)
        return false if item.flat? && item.schedule.sum.positive?
        item.minimum_cents.to_i <= self.class.monthly_interest(item.balance_cents, item.effective_rate_bps)
      end

      def stuck_items = @stuck_items ||= items.select { stuck?(it) }

      def ordered_items
        @ordered_items ||= begin
          payable = items.reject { stuck?(it) }.each_with_index.to_a
          sorted = case strategy
          when "highest_interest"
            payable.sort_by { |item, i| [ -item.effective_rate_bps, item.balance_cents, i ] }
          when "smallest_balance"
            payable.sort_by { |item, i| [ item.balance_cents, -item.effective_rate_bps, i ] }
          end
          sorted.map(&:first)
        end
      end

      # rollover: false is "minimums only": each debt pays its own minimum and
      # nothing more, even after others are paid off.
      def simulate(rollover:, extra:)
        live = ordered_items
        balance = live.to_h { [ it.key, it.balance_cents ] }
        interest = Hash.new(0)
        payoff = {}
        timeline = []
        budget = live.sum(&:first_payment_cents) + extra

        month = 0
        while month < max_months && balance.values.any?(&:positive?)
          month += 1
          live.each do |item|
            next if item.flat? || balance[item.key].zero?
            added = self.class.monthly_interest(balance[item.key], item.annual_rate_bps)
            balance[item.key] += added
            interest[item.key] += added
          end

          paid = 0
          live.each do |item|
            next if balance[item.key].zero?
            pay = [ minimum_for(item, month, balance[item.key]), balance[item.key] ].min
            balance[item.key] -= pay
            paid += pay
          end

          if rollover
            pool = budget - paid
            live.each do |item|
              break unless pool.positive?
              next if balance[item.key].zero?
              pay = [ pool, balance[item.key] ].min
              balance[item.key] -= pay
              pool -= pay
            end
          end

          live.each { |item| payoff[item.key] ||= month if balance[item.key].zero? }
          timeline << balance.dup
        end

        capped = balance.values.any?(&:positive?)
        Outcome.new(months: capped ? nil : month, interest_cents: interest.values.sum, payoff_months: payoff,
          interest_by_key: interest, timeline: timeline, capped: capped)
      end

      # A Dura loan pays its agreed instalment for that month (the remaining
      # balance once the plan runs past them); an outside debt its minimum.
      def minimum_for(item, month, owed)
        return item.minimum_cents unless item.flat?
        item.schedule[month - 1] || owed
      end
  end
end
