module Mukando
  # F5 / R27 / M8: the keeper reviews the share-out (ShareOut) and finalises
  # it. Each positive line is recorded as share_out entries from the pool's
  # locations (largest available first), and each member confirms what she
  # received. Whatever was left on a loan comes off the borrower's share
  # (settled_from_share_cents). The lines are kept on the cycle as finalised,
  # and the cycle closes.
  #
  # Refused before the cycle's last day, while anything in the book is still
  # waiting for confirmation, or while anyone's line is negative ("still
  # owes"): nothing is automated for a debt (M8).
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
        if share_out.owing_lines.any?
          owing = share_out.owing_lines.map { "#{it.member.display_name} still owes #{fmt(it.still_owes_cents)}" }
          raise Error, "#{owing.to_sentence}. Record what she pays, or a write-off everyone agrees to, first."
        end
        if share_out.total_cents > book.pool_total_cents
          raise Error, "The pool holds #{fmt(book.pool_total_cents)}, less than the share-out of #{fmt(share_out.total_cents)}."
        end

        pay_out!(book, cycle, share_out.payable_lines)
        cycle_book.loans.select(&:open?).each { it.update!(settled_from_share_cents: it.settled_from_share_cents + it.remaining_cents) }
        cycle.update!(status: "closed", closed_at: Time.current, closed_by_member: actor,
          share_out: { "finalised_on" => today.iso8601, "interest_cents" => share_out.interest_cents,
                       "lines" => share_out.lines.map { it.to_h.stringify_keys } })
        # C-7: a member who withdrew is pseudonymised once her cycle has closed.
        cycle_book.participants.select(&:settling_only?).each { it.pseudonymised? ? it.update!(left_at: Time.current) : it.pseudonymise! }
        cycle
      end

      def pay_out!(book, cycle, lines)
        available = group.locations.to_a.to_h { [ it, book.available_cents(it) ] }.select { |_, c| c.positive? }
        lines.each do |line|
          left = line.net_cents
          available.sort_by { |loc, c| [ -c, loc.id ] }.each do |location, cents|
            break if left.zero?
            take = [ cents, left ].min
            next unless take.positive?
            record!(involved: [ line.member ], kind: "share_out", cycle: cycle, member: line.member,
              amount_cents: take, from_location: location)
            available[location] -= take
            left -= take
          end
        end
      end
  end
end
