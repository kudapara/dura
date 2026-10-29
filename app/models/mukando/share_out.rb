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
  #   (a) she pays: a loan repayment or a late round payment, recorded and
  #       confirmed;
  #   (b) a write-off the keeper records, agreed by the members who bear it.
  #
  # Who bears a write-off (M21, replacing M19's split):
  #   - her own credits settle what she owes the POOL first (what is left on
  #     her loans), then what she owes MEMBERS (round money for their
  #     months), pro rata by largest remainder;
  #   - the unpaid rest of each debt is borne by its creditor: round money
  #     owed to a member comes off THAT member's line only; a pool debt comes
  #     off the other members' positive lines in proportion, by largest
  #     remainder.
  # Once confirmed, her line comes up by written_off_cents (to zero for the
  # whole of it) and each bearer's line goes down by write_off_share_cents,
  # so the lines still sum to the pool. A write-off never counts for more
  # than she still owes (if she pays some afterwards, the bearers give up
  # less, in the same proportions).
  class ShareOut
    Line = Data.define(:member, :savings_in_cents, :interest_cents, :pot_due_cents, :round_due_in_cents,
      :loan_owed_cents, :round_owed_cents, :missed_savings_cents, :written_off_cents, :write_off_share_cents) do
      def credits_cents = savings_in_cents + interest_cents + pot_due_cents + round_due_in_cents + written_off_cents
      def deductions_cents = loan_owed_cents + round_owed_cents + write_off_share_cents
      def net_cents = credits_cents - deductions_cents
      def still_owes_cents = [ -net_cents, 0 ].max
      def to_h = super.except(:member).merge(member_id: member.id, net_cents: net_cents)
    end

    # One thing a member owes at the share-out. creditor nil: the pool (what
    # is left on her loans); otherwise the member whose month's round it is.
    Debt = Data.define(:creditor, :month_index, :cents) do
      def pool? = creditor.nil?
    end

    attr_reader :cycle_book, :today

    # assume_confirmed: waiting write-off entries to count as if everyone had
    # confirmed them (to show each member what agreeing would mean).
    # assume_write_off: members whose whole debt counts as written off before
    # anything is recorded (the keeper's preview on the share-out screen).
    def initialize(cycle_book, today = cycle_book.cycle.group.today, assume_confirmed: [], assume_write_off: [])
      @cycle_book, @today = cycle_book, today
      @assume_confirmed = Array(assume_confirmed).map(&:id)
      @assume_write_off = Array(assume_write_off).map(&:id)
    end

    # Write-offs recorded for this cycle that still stand, by status.
    def write_offs = cycle_book.entries.select { it.kind == "write_off" }
    def counted_write_offs = write_offs.select { it.confirmed? || @assume_confirmed.include?(it.id) }
    def waiting_write_offs = write_offs.select(&:waiting?)
    def agreed_write_offs = write_offs.select(&:confirmed?)

    def cycle = cycle_book.cycle

    # Loan charges the pool earned: every loan the borrower confirmed.
    def interest_cents = earning_loans.sum(&:charge_cents)

    def lines
      @lines ||= apply_write_offs(base_lines)
    end

    def line_for(member) = lines.find { it.member.id == member.id }
    def base_line_for(member) = base_lines.find { it.member.id == member.id }
    def total_cents = lines.sum(&:net_cents)
    def payable_lines = lines.select { it.net_cents.positive? }
    def payable_cents = payable_lines.sum(&:net_cents)
    def owing_lines = lines.select { it.net_cents.negative? }
    def owing_cents = owing_lines.sum(&:still_owes_cents)

    # What a member still owes, less a write-off already recorded for her
    # (waiting or confirmed): what a new write-off could cover.
    def write_off_room_cents(member)
      base = base_line_for(member) or return 0
      [ base.still_owes_cents - write_offs.select { it.member_id == member.id }.sum(&:amount_cents), 0 ].max
    end

    # What she owes at the share-out, debt by debt (before any write-off):
    # the pool (her loans), then round money by month, owed to its recipient.
    def debts(member)
      base = base_line_for(member) or return []
      pool = base.loan_owed_cents.positive? ? [ Debt.new(creditor: nil, month_index: nil, cents: base.loan_owed_cents) ] : []
      pool + round_owed[member.id].reject { |idx, _| my_months(member).include?(idx) }.map do |idx, cents|
        Debt.new(creditor: participant(cycle.recipient(idx)&.id), month_index: idx, cents: cents)
      end
    end

    # What her own credits leave unpaid of each debt: they settle the pool
    # first, then the members pro rata (largest remainder). The unpaid parts
    # sum to what she still owes.
    def unpaid_debts(member)
      base = base_line_for(member) or return []
      pool, owed_to_members = debts(member).partition(&:pool?)
      left = base.credits_cents
      pool = pool.map { |d| paid = [ left, d.cents ].min; left -= paid; d.with(cents: d.cents - paid) }
      paid = self.class.largest_remainder([ left, owed_to_members.sum(&:cents) ].min, owed_to_members.map(&:cents))
      (pool + owed_to_members.each_with_index.map { |d, i| d.with(cents: d.cents - paid[i]) }).select { it.cents.positive? }
    end

    # Who gives up how much if `cents` of what she owes is written off
    # (default: all of it): { member_id => cents }. Sums to `cents` unless a
    # pool debt finds no positive line to come off.
    def write_off_bearers(member, cents = base_line_for(member)&.still_owes_cents.to_i)
      unpaid = unpaid_debts(member)
      cents = [ cents, unpaid.sum(&:cents) ].min
      return {} unless cents.positive?
      parts = self.class.largest_remainder(cents, unpaid.map(&:cents))
      sharing = base_lines.reject { it.member.id == member.id }
      bearers = Hash.new(0)
      unpaid.each_with_index do |debt, i|
        next if parts[i].zero?
        if debt.pool?
          self.class.largest_remainder(parts[i], sharing.map { [ it.net_cents, 0 ].max })
            .each_with_index { |c, j| bearers[sharing[j].member.id] += c }
        else
          bearers[debt.creditor.id] += parts[i]
        end
      end
      bearers.select { |_, c| c.positive? }
    end

    # Who carries what was written off for her (her line's written_off_cents),
    # for "Written off by Chipo" on her breakdown.
    def write_off_bearer_members(member)
      line = line_for(member) or return []
      write_off_bearers(member, line.written_off_cents).keys.filter_map { participant(it) }
    end

    # The members she owes round money to (before any write-off), for
    # "Round money she still owes Chipo".
    def round_creditors(member) = debts(member).reject(&:pool?).map(&:creditor).compact.uniq(&:id)

    # Which M21 rules decide what a write-off for `member` takes off
    # `bearer`'s line: :pool (a loan, everyone else in proportion) and/or
    # :round (round money she owes `bearer`, off her line only).
    def write_off_rules_for(member, bearer)
      unpaid_debts(member).filter_map do |debt|
        if debt.pool? then :pool
        elsif debt.creditor&.id == bearer.id then :round
        end
      end.uniq
    end

    # A write-off counts at finalise only if the members who would bear it
    # NOW are the ones who were asked and agreed (its confirmation rows; the
    # keeper's own is one of them). A late repayment or a reversal can move
    # the lines after it was agreed, and then someone would carry a part she
    # never agreed to: the keeper reverses it and records it again.
    def same_bearers?(write_off)
      member = participant(write_off.member_id) or return true
      now = write_off_bearers(member, write_off.amount_cents).keys.select { participant(it)&.active? }
      now.sort == write_off.confirmations.map(&:member_id).sort
    end

    # Before any write-off.
    def base_lines
      @base_lines ||= begin
        members = cycle_book.participants
        savings = members.to_h { [ it.id, cycle_book.savings_in_cents(it.id) ] }
        interest = self.class.largest_remainder(interest_cents, members.map { savings[it.id] })
        months = due_months
        members.each_with_index.map do |m, i|
          mine = my_months(m)
          Line.new(member: m, savings_in_cents: savings[m.id], interest_cents: interest[i],
            pot_due_cents: months.select { mine.include?(it.index) }.sum { it.pot_cents - it.paid_out_cents },
            round_due_in_cents: round_owed.except(m.id).values.sum { |by_month| by_month.slice(*mine).values.sum },
            loan_owed_cents: cycle_book.loans_for(m.id).select(&:open?).sum(&:remaining_cents),
            round_owed_cents: round_owed[m.id].reject { |idx, _| mine.include?(idx) }.values.sum,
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
      def due_months = @due_months ||= cycle_book.months.select { it.due_on <= today }
      def my_months(member) = due_months.select { it.recipient&.id == member.id }.map(&:index)
      def participant(id) = cycle_book.participants.find { it.id == id }

      def round_owed
        @round_owed ||= cycle_book.participants.to_h { [ it.id, cycle_book.round_owed_by_month(it.id, today) ] }
      end

      def apply_write_offs(base)
        forgiven = base.to_h do |line|
          counted = counted_write_offs.select { it.member_id == line.member.id }.sum(&:amount_cents)
          counted = line.still_owes_cents if @assume_write_off.include?(line.member.id)
          [ line.member.id, [ counted, line.still_owes_cents ].min ]
        end
        return base if forgiven.values.sum.zero?
        borne = Hash.new(0)
        base.each do |line|
          next unless forgiven[line.member.id].positive?
          write_off_bearers(line.member, forgiven[line.member.id]).each { |id, c| borne[id] += c }
        end
        base.map { it.with(written_off_cents: forgiven[it.member.id], write_off_share_cents: borne[it.member.id]) }
      end

      def earning_loans = cycle_book.loans.select { it.disbursement&.confirmed? }
  end
end
