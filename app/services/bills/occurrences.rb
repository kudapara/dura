module Bills
  # Turns a bill's due dates into rows so they can be paid, skipped or edited.
  #
  # It is safe to call on every read: the unique index on (bill_id, due_on)
  # makes it an idempotent insert. Callers bound the window (a month, a week,
  # a bill's own history); nothing is generated forever into the future.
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
      rows = @household.bills.active.includes(:envelope).flat_map do |bill|
        bill.due_dates_between(@from, @to).map do |date|
          { household_id: @household.id, bill_id: bill.id, due_on: date, amount_cents: bill.amount_cents,
            created_at: now, updated_at: now }
        end
      end
      QuietSql.call { BillOccurrence.insert_all(rows, unique_by: %i[bill_id due_on]) } if rows.any?
    end
  end
end
