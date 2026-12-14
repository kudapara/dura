module Planning
  # The month as a plan, not a balance: what the household expects to come in
  # against what it has already promised to pay. "Left after commitments" is
  # expected income minus bills still due, and the warnings say when that
  # plan doesn't hold.
  #
  # This is a read model. It materialises bill occurrences and expected pay
  # dates for its window first, so every figure is a real row, and nothing
  # here moves money.
  class Month
    attr_reader :household, :range, :today, :bills

    def initialize(household, at: Time.current)
      @household = household
      @range = household.month_range(at)
      @today = at.in_time_zone(household.zone).to_date
      @bills = Bills::Month.new(household, at: at)
    end

    def prepare!
      bills.prepare!
      ExpectedIncomes::Occurrences.ensure_for(household, from: window_start, to: window_end)
      self
    end

    def window_start = [ today - 1.year, range.begin.to_date ].min
    def window_end = [ range.end.to_date, today + 14 ].max

    def month_dates = @month_dates ||= range.begin.to_date..(range.end.to_date - 1)

    def occurrences
      @occurrences ||= household.expected_income_occurrences.includes(:expected_income, :received_entry)
        .where(expected_on: window_start..window_end).ordered.to_a
    end

    def month_occurrences = @month_occurrences ||= occurrences.select { |o| month_dates.cover?(o.expected_on) }

    # --- Expected income -------------------------------------------------------

    # Everything expected this month, whether it arrived or not: once it
    # arrived the cash is in the envelopes and the bills still come out of it.
    # Multi-currency: these are the home currency's (exactly as before for a
    # single-currency household); by_currency has the plan per currency. The
    # plan never adds income or bills across currencies.
    def home = household.currency_code
    def home_occurrences = month_occurrences.select { |o| o.expected_income.currency_code == home }
    def expected_cents = home_occurrences.sum(&:amount_cents)
    def received_cents = home_occurrences.select(&:received?).sum(&:amount_cents)
    def still_expected_cents = home_occurrences.reject(&:received?).sum(&:amount_cents)

    def currency_codes
      ([ home ] + month_occurrences.map { it.expected_income.currency_code }.uniq.sort + bills.currency_codes).uniq
    end

    def multi_currency? = currency_codes.size > 1

    # { "ZWG" => { expected:, received:, still_expected:, bills_due:, left_after_commitments: } }
    def by_currency
      @by_currency ||= currency_codes.index_with do |code|
        incomes = month_occurrences.select { |o| o.expected_income.currency_code == code }
        expected = incomes.sum(&:amount_cents)
        due = bills.totals_by_currency.dig(code, :still_due).to_i
        { expected: expected, received: incomes.select(&:received?).sum(&:amount_cents),
          still_expected: incomes.reject(&:received?).sum(&:amount_cents), bills_due: due,
          left_after_commitments: expected - due }
      end
    end

    # --- Bills -----------------------------------------------------------------

    def bills_due_cents = bills.still_due_cents
    def bills_committed_cents = bills.committed_cents

    # --- The figure ------------------------------------------------------------

    def left_after_commitments_cents = expected_cents - bills_due_cents
    def over_committed? = bills_due_cents > expected_cents

    # Is there anything to plan with? Without expected income the figure is
    # just minus the bills, so surfaces prompt to add some instead of showing it.
    def planning? = expected_cents.positive?

    # The next pay date still expected, today or later.
    def next_expected
      @next_expected ||= occurrences.select(&:open?).find { |o| o.expected_on >= today }
    end

    def next_expected_on = next_expected&.expected_on

    # Open bills that fall due before the next expected income arrives.
    def bills_before_next_income
      return [] unless next_expected_on
      bills.open_occurrences.select { |o| o.due_on < next_expected_on }.sort_by(&:due_on)
    end

    # --- Warnings --------------------------------------------------------------

    # Each: { code:, message: }. Codes are stable for the API and CLI.
    def warnings
      list = []
      if planning? && over_committed?
        list << { code: "over_committed",
          message: "This month's bills still due (#{household.format_money(bills_due_cents)}) are more than the income you expect (#{household.format_money(expected_cents)})." }
      end
      if planning? && next_expected_on && bills_before_next_income.any?
        first = bills_before_next_income.first
        list << { code: "bill_before_income",
          message: "#{first.bill.name} is due #{I18n.l(first.due_on, format: :short)} before your next expected income " \
            "(#{next_expected.expected_income.name}, #{I18n.l(next_expected_on, format: :short)})." }
      end
      list
    end
  end
end
