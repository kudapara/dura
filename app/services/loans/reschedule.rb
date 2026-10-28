module Loans
  # R10: spread what is left over a new number of months from a new start
  # month. Instalments already fully repaid stay as they are; the rest of the
  # agreed total is re-split the same way as a new plan (N4). The total never
  # changes and there is no penalty (D3, L-4).
  class Reschedule < Base
    def initialize(loan:, user:, months:, start_on: nil)
      super(loan:, user:)
      @months, @start_on = months, start_on
    end

    private
      def perform
        open!
        member!
        unless @months.is_a?(Integer) && @months.between?(1, Loan::MAX_MONTHS)
          raise Ledger::Error, "Pick between 1 and #{Loan::MAX_MONTHS} months."
        end
        rows = loan.schedule.rows
        kept = rows.take_while { it.paid_cents == it.amount_cents }
        rest = loan.total_cents - kept.sum(&:amount_cents)
        replaced = rows.drop(kept.size)
        raise Ledger::Error, "Nothing is left to reschedule." if replaced.empty?
        raise Ledger::Error, "That's more months than cents left to repay." if @months > rest

        first_due = Schedule.due_on_for(household, @start_on.presence || replaced.first.due_on)
        raise Ledger::Error, "Start this month or later." if first_due < household.month_range.begin.to_date

        loan.instalments.where(position: kept.size + 1..).delete_all
        Schedule.plan(rest, @months, first_due).each.with_index(kept.size + 1) do |(due_on, cents), position|
          loan.instalments.create!(household: household, position: position, due_on: due_on, amount_cents: cents)
        end
        event!("rescheduled", details: { months: @months, start_on: first_due.iso8601, replaced: replaced.size })
        loan.reload
      end
  end
end
