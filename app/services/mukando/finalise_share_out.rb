module Mukando
  # F5 / R27 / M8: the keeper reviews the share-out (ShareOut) and finalises
  # it. Each positive line is recorded as share_out entries exactly as the
  # PaymentPlan the ready screen shows (which place pays her how much), and
  # each member confirms what she received. Whatever was left on a loan comes off the borrower's share
  # (settled_from_share_cents). The lines are kept on the cycle as finalised,
  # and the cycle closes.
  #
  # Refused before the cycle's last day, while anything in the book is still
  # waiting for confirmation, while an agreed write-off would now fall on
  # other members than the ones who agreed to it (Nick, after 3b), or while
  # anyone's line is negative ("still owes"): nothing is automated for a debt
  # (M8).
  class FinaliseShareOut < Base
    attr_reader :group, :user

    def initialize(group:, user:)
      @group, @user = group, user
    end

    private
      def perform
        keeper!
        cycle = open_cycle!
        raise Error, "The share-out can be finalised from #{Mukando.format_date(cycle.ends_on)}." if today < cycle.ends_on
        book = group.book
        raise Error, "Some entries are still waiting for confirmation. Settle them first." if book.waiting.any?
        cycle_book = book.cycle(cycle)
        share_out = cycle_book.share_out(today)
        changed = share_out.agreed_write_offs.find { !share_out.same_bearers?(it) }
        if changed
          raise Error, "Shares changed since the write-off for #{changed.member.display_name} was agreed. Reverse it and record it again."
        end
        if share_out.owing_lines.any?
          owing = share_out.owing_lines.map { "#{it.member.display_name} still owes #{fmt(it.still_owes_cents)}" }
          raise Error, "#{owing.to_sentence}. Record what she pays, or a write-off the group agrees to, first."
        end
        if share_out.total_cents > book.pool_total_cents
          raise Error, "The pool holds #{fmt(book.pool_total_cents)}, less than the share-out of #{fmt(share_out.total_cents)}."
        end

        plan = PaymentPlan.new(book, share_out.payable_lines)
        raise Error, "The places hold #{fmt(plan.planned_cents)} that can be paid out, #{fmt(plan.short_cents)} short." unless plan.covered?
        plan.payments.each do |payment|
          record!(involved: [ payment.member ], kind: "share_out", cycle: cycle, member: payment.member,
            amount_cents: payment.cents, from_location: payment.location)
        end
        cycle_book.loans.select(&:open?).each { it.update!(settled_from_share_cents: it.settled_from_share_cents + it.remaining_cents) }
        cycle.update!(status: "closed", closed_at: Time.current, closed_by_member: actor,
          share_out: { "finalised_on" => today.iso8601, "interest_cents" => share_out.interest_cents,
                       "lines" => share_out.lines.map { it.to_h.stringify_keys } })
        # C-7: a member who withdrew is pseudonymised once her cycle has closed.
        cycle_book.participants.select(&:settling_only?).each { it.pseudonymised? ? it.update!(left_at: Time.current) : it.pseudonymise! }
        cycle
      end
  end
end
