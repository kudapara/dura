module Mukando
  # The end-of-cycle share-out (R27, R42, R43, M8), computed from confirmed
  # entries only. For each member of the cycle:
  #
  #   + savings she paid in (confirmed savings parts)
  #   + her share of the loan charges: charges x her savings / all savings,
  #     in cents by largest remainder, so the shares sum exactly to the
  #     charges (nobody saved: no charges to share)
  #   + round money for her month that was received but not yet paid out
  #   + round money others still owe for her month (taken off their lines)
  #   - what is left on her loans (it comes off her share instead)
  #   - round money she still owes for other members' months
  #
  # Missed savings show as owed during the cycle (R41). At share-out she gets
  # back only what she paid in, which settles them; they are not taken off a
  # second time (that would be a fine, K4). missed_savings_cents is reported.
  #
  # The lines sum to the pool's cash for the cycle. A negative line is "still
  # owes $X": nothing is automated, and the keeper can't finalise until it is
  # settled (M19), either way:
  #   (a) she pays: a repayment or a late contribution, recorded and confirmed;
  #   (b) a write-off: the keeper records it and EVERY other active member
  #       confirms it. Once confirmed, her line comes up to zero
  #       (written_off_cents) and the same amount comes off the others'
  #       positive lines in proportion to them, by largest remainder
  #       (write_off_share_cents), so the lines still sum to the pool. A
  #       write-off never counts for more than she still owes (if she pays
  #       some afterwards, the others give up less).
  class ShareOut
    Line = Data.define(:member, :savings_in_cents, :interest_cents, :pot_due_cents, :round_due_in_cents,
      :loan_owed_cents, :round_owed_cents, :missed_savings_cents, :written_off_cents, :write_off_share_cents) do
      def credits_cents = savings_in_cents + interest_cents + pot_due_cents + round_due_in_cents + written_off_cents
      def deductions_cents = loan_owed_cents + round_owed_cents + write_off_share_cents
      def net_cents = credits_cents - deductions_cents
      def still_owes_cents = [ -net_cents, 0 ].max
      def to_h = super.except(:member).merge(member_id: member.id, net_cents: net_cents)
    end

    attr_reader :cycle_book, :today

    # assume_confirmed: waiting write-off entries to count as if everyone had
    # confirmed them (to show each member what agreeing would mean).
    def initialize(cycle_book, today = cycle_book.cycle.group.today, assume_confirmed: [])
      @cycle_book, @today, @assume_confirmed = cycle_book, today, Array(assume_confirmed).map(&:id)
    end

    # Write-offs recorded for this cycle that still stand, by status.
    def write_offs = cycle_book.entries.select { it.kind == "write_off" }
    def counted_write_offs = write_offs.select { it.confirmed? || @assume_confirmed.include?(it.id) }
    def waiting_write_offs = write_offs.select(&:waiting?)

    def cycle = cycle_book.cycle

    # Loan charges the pool earned: every loan the borrower confirmed.
    def interest_cents = earning_loans.sum(&:charge_cents)

    def lines
      @lines ||= apply_write_offs(base_lines)
    end

    def line_for(member) = lines.find { it.member.id == member.id }
    def total_cents = lines.sum(&:net_cents)
    def payable_lines = lines.select { it.net_cents.positive? }
    def owing_lines = lines.select { it.net_cents.negative? }

    # What a member still owes, less a write-off already recorded for her
    # (waiting or confirmed): what a new write-off could cover.
    def write_off_room_cents(member)
      base = base_lines.find { it.member.id == member.id } or return 0
      [ [ -base.net_cents, 0 ].max - write_offs.select { it.member_id == member.id }.sum(&:amount_cents), 0 ].max
    end

    # Before any write-off.
    def base_lines
      @base_lines ||= begin
        members = cycle_book.participants
        savings = members.to_h { [ it.id, cycle_book.savings_in_cents(it.id) ] }
        interest = self.class.largest_remainder(interest_cents, members.map { savings[it.id] })
        owed = members.to_h { [ it.id, cycle_book.round_owed_by_month(it.id, today) ] }
        months = cycle_book.months.select { it.due_on <= today }
        members.each_with_index.map do |m, i|
          my_months = months.select { it.recipient&.id == m.id }.map(&:index)
          Line.new(member: m, savings_in_cents: savings[m.id], interest_cents: interest[i],
            pot_due_cents: months.select { my_months.include?(it.index) }.sum { it.pot_cents - it.paid_out_cents },
            round_due_in_cents: owed.except(m.id).values.sum { |by_month| by_month.slice(*my_months).values.sum },
            loan_owed_cents: cycle_book.loans_for(m.id).select(&:open?).sum(&:remaining_cents),
            round_owed_cents: owed[m.id].reject { |idx, _| my_months.include?(idx) }.values.sum,
            missed_savings_cents: cycle_book.savings_owed_cents(m.id, today), written_off_cents: 0, write_off_share_cents: 0)
        end
      end
    end

    # Split `total` in proportion to `weights`, in whole cents, summing
    # exactly to `total`: floor each share, then hand the leftover cents one
    # at a time to the largest remainders (ties: earlier position first).
    def self.largest_remainder(total, weights)
      sum = weights.sum
      return Array.new(weights.size, 0) if sum.zero? || total.zero?
      floors = weights.map { (total * it) / sum }
      remainders = weights.each_with_index.map { |w, i| [ (total * w) % sum, -i ] }
      left = total - floors.sum
      remainders.each_with_index.sort_by { |(r, tie), _| [ -r, -tie ] }.first(left).each { |_, i| floors[i] += 1 }
      floors
    end

    private
      def apply_write_offs(base)
        forgiven = base.to_h do |line|
          [ line.member.id, [ counted_write_offs.select { it.member_id == line.member.id }.sum(&:amount_cents), line.still_owes_cents ].min ]
        end
        total = forgiven.values.sum
        return base if total.zero?
        sharing = base.map { [ it.net_cents, 0 ].max }
        shares = self.class.largest_remainder(total, sharing)
        base.each_with_index.map do |line, i|
          line.with(written_off_cents: forgiven[line.member.id], write_off_share_cents: shares[i])
        end
      end

      def earning_loans = cycle_book.loans.select { it.disbursement&.confirmed? }
  end
end
