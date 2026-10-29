module Loans
  # R10 / AE3: skip the next unsettled instalment. It and every later one move
  # a month on, so the plan ends a month later. The total never changes and
  # there is no penalty (L-4).
  class Skip < Base
    private
      def perform
        open!
        member!
        row = loan.schedule.next_due or raise(Ledger::Error, "Nothing is left to skip.")
        moving = loan.instalments.where(position: row.position..).to_a
        moving.each { it.update!(due_on: it.due_on.advance(months: 1)) }
        event!("skipped", details: { position: row.position, from: row.due_on.iso8601,
          to: row.due_on.advance(months: 1).iso8601 })
        loan
      end
  end
end
