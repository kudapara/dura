module ExpectedIncomes
  # Turns an expected income's pay dates into rows so each one can be received
  # (or shown as late). Safe to call on every read: the unique index on
  # (expected_income_id, expected_on) makes it an idempotent insert. Callers
  # bound the window; nothing is generated forever into the future.
  class Occurrences
    def self.ensure_for(household, from:, to:)
      new(household, from: from.to_date, to: to.to_date).ensure
    end

    def initialize(household, from:, to:)
      @household = household
      @from = from
      @to = to
    end

    def ensure
      return if @from > @to
      now = Time.current
      rows = @household.expected_incomes.active.flat_map do |income|
        income.due_dates_between(@from, @to).map do |date|
          { household_id: @household.id, expected_income_id: income.id, expected_on: date,
            amount_cents: income.amount_cents, created_at: now, updated_at: now }
        end
      end
      QuietSql.call { ExpectedIncomeOccurrence.insert_all(rows, unique_by: %i[expected_income_id expected_on]) } if rows.any?
    end
  end
end
