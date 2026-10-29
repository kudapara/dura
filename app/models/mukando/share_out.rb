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
  # settled (a repayment or a late contribution recorded and confirmed).
  class ShareOut
    Line = Data.define(:member, :savings_in_cents, :interest_cents, :pot_due_cents, :round_due_in_cents,
      :loan_owed_cents, :round_owed_cents, :missed_savings_cents) do
      def credits_cents = savings_in_cents + interest_cents + pot_due_cents + round_due_in_cents
      def deductions_cents = loan_owed_cents + round_owed_cents
      def net_cents = credits_cents - deductions_cents
      def still_owes_cents = [ -net_cents, 0 ].max
      def to_h = super.except(:member).merge(member_id: member.id, net_cents: net_cents)
    end

    attr_reader :cycle_book, :today

    def initialize(cycle_book, today = cycle_book.cycle.group.today)
      @cycle_book, @today = cycle_book, today
    end

    def cycle = cycle_book.cycle

    # Loan charges the pool earned: every loan the borrower confirmed.
    def interest_cents = earning_loans.sum(&:charge_cents)

    def lines
      @lines ||= begin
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
            missed_savings_cents: cycle_book.savings_owed_cents(m.id, today))
        end
      end
    end

    def line_for(member) = lines.find { it.member.id == member.id }
    def total_cents = lines.sum(&:net_cents)
    def payable_lines = lines.select { it.net_cents.positive? }
    def owing_lines = lines.select { it.net_cents.negative? }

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
      def earning_loans = cycle_book.loans.select { it.disbursement&.confirmed? }
  end
end
