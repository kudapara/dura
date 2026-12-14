module Planning
  # Suggests how to split cash that just came in, so payday takes one tap
  # instead of arithmetic. The order is the point:
  #
  #   1. bills due before the next payday (overdue first),
  #   2. each envelope's budget shortfall for the month,
  #   3. the rest to the piggy.
  #
  # It only SUGGESTS. The cash-in form is pre-filled and the person edits and
  # confirms; nothing is recorded here. The arithmetic is plain Ruby.
  class Payday
    Line = Struct.new(:envelope_id, :name, :amount_cents, :reason, keyword_init: true) do
      def bill? = reason == :bill
      def budget? = reason == :budget
      def piggy? = reason == :piggy
    end

    attr_reader :household, :cash_cents, :at

    def initialize(household, cash_cents:, at: Time.current)
      @household = household
      @cash_cents = cash_cents.to_i
      @at = at
    end

    def call
      return result([], 0) unless cash_cents.positive?

      month = Bills::Month.new(household, at: at).prepare!
      payday = next_payday
      left = cash_cents
      lines = []

      bills_due_before(month, payday).each do |occurrence|
        break if left.zero?
        give = [ occurrence.remaining_cents, left ].min
        next if give.zero?
        add(lines, occurrence.bill.envelope_id, occurrence.bill.envelope.name, give, :bill)
        left -= give
      end

      snapshot = Ledger::Snapshot.new(household, at: at)
      # The payday plan is a split of home-currency cash: other currencies'
      # envelopes and bills are left out, never converted (multi-currency).
      snapshot.spendable.select { it.currency_code == household.currency_code }.each do |envelope|
        break if left.zero?
        # Bills already set aside for this envelope will be paid out of its
        # budget, so they count against its shortfall.
        set_aside = lines.select { |l| l.envelope_id == envelope.id }.sum(&:amount_cents)
        give = [ snapshot.need_cents(envelope) - set_aside, left ].min
        next unless give.positive?
        add(lines, envelope.id, envelope.name, give, :budget)
        left -= give
      end

      if left.positive? && snapshot.piggy
        add(lines, snapshot.piggy.id, snapshot.piggy.name, left, :piggy)
        left = 0
      end

      result(lines, left)
    end

    private
      def next_payday
        @next_payday ||= begin
          ExpectedIncomes::Occurrences.ensure_for(household, from: household.today, to: household.today + 60)
          household.expected_income_occurrences.includes(:received_entry)
            .where(expected_on: household.today..).ordered.find(&:open?)&.expected_on ||
            (household.month_range(at).end.to_date - 1)
        end
      end

      def bills_due_before(month, payday)
        month.occurrences.select { |o| o.open? && o.due_on <= payday && o.bill.currency_code == household.currency_code }.sort_by { |o| [ o.due_on, o.id ] }
      end

      # One line per envelope, in first-touched order.
      def add(lines, envelope_id, name, amount_cents, reason)
        line = lines.find { |l| l.envelope_id == envelope_id }
        if line
          line.amount_cents += amount_cents
        else
          lines << Line.new(envelope_id: envelope_id, name: name, amount_cents: amount_cents, reason: reason)
        end
      end

      def result(lines, unallocated_cents)
        {
          payday_on: next_payday,
          lines: lines,
          allocated_cents: lines.sum(&:amount_cents),
          unallocated_cents: unallocated_cents
        }
      end
  end
end
