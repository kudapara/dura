module Mukando
  # A cycle's figures under its frozen rules (M5, R25, R32, R41). All derived
  # from the group's Book; confirmed money only, with waiting money alongside.
  #
  #   pot for month m      = round parts CONFIRMED for month m (late ones too)
  #   left to pay out      = pot - payouts recorded for m (any status)
  #   owed by a member     = for every month whose day has come:
  #                          round_cents - her confirmed round part (owed to
  #                          that month's recipient) and savings_cents - her
  #                          confirmed savings part (owed to the pool)
  #   lendable             = confirmed savings parts + confirmed repayments
  #                          - loans out (any status but reversed). Never
  #                          round money (M7).
  class CycleBook
    # waiting = pending + disputed; disputed_cents is the disputed part (M20 #2).
    Row = Data.define(:member, :round_paid_cents, :savings_paid_cents, :round_waiting_cents, :savings_waiting_cents, :disputed_cents) do
      def paid_cents = round_paid_cents + savings_paid_cents
      def waiting_cents = round_waiting_cents + savings_waiting_cents
      def pending_cents = waiting_cents - disputed_cents
    end

    Month = Data.define(:index, :due_on, :recipient, :rows, :pot_cents, :paid_out_cents, :payout_waiting_cents, :rules) do
      def left_cents = pot_cents - paid_out_cents - payout_waiting_cents
      def paid_rows = rows.select { it.round_paid_cents >= rules.round_cents && it.savings_paid_cents >= rules.savings_cents }
      def missing_rows = rows - paid_rows
    end

    # contributed_waiting_cents = pending + disputed; contributed_disputed_cents
    # the disputed part. owed_clearing_cents: how much of what she owes a
    # contribution waiting for her own confirmation would clear (M20 #4).
    Position = Data.define(:member, :contributed_cents, :contributed_waiting_cents, :contributed_disputed_cents,
      :round_owed_cents, :savings_owed_cents, :owed_clearing_cents,
      :payout_month_index, :payout_due_on, :payout_received_cents, :loan_owed_cents, :expected_share_out_cents) do
      def owed_cents = round_owed_cents + savings_owed_cents
      def contributed_pending_cents = contributed_waiting_cents - contributed_disputed_cents
    end

    attr_reader :cycle, :book

    def initialize(cycle, book = cycle.group.book)
      @cycle, @book = cycle, book
    end

    def entries = @entries ||= book.entries.select { it.cycle_id == cycle.id }
    def confirmed = entries.select(&:confirmed?)
    def waiting = entries.select(&:waiting?)
    def pending = entries.select(&:pending?)
    def disputed = entries.select(&:disputed?)
    def participants = @participants ||= cycle.turns.includes(member: :user).map(&:member)

    # Sum of one part ("round" or "savings") of a member's contributions.
    def part_cents(member_id, month_index, part, list = confirmed)
      list.select { it.kind == "contribution" && it.member_id == member_id && it.month_index == month_index }
        .sum { it.public_send("#{part}_cents") }
    end

    # What can still be recorded for this member and month (anything already
    # recorded, confirmed or not, counts, so nothing is recorded twice).
    def part_unrecorded_cents(member_id, month_index, part)
      cycle.public_send("#{part}_cents") - part_cents(member_id, month_index, part, entries)
    end

    def month(index)
      rows = participants.map do |m|
        Row.new(member: m, round_paid_cents: part_cents(m.id, index, :round), savings_paid_cents: part_cents(m.id, index, :savings),
          round_waiting_cents: part_cents(m.id, index, :round, waiting), savings_waiting_cents: part_cents(m.id, index, :savings, waiting),
          disputed_cents: part_cents(m.id, index, :round, disputed) + part_cents(m.id, index, :savings, disputed))
      end
      payouts = entries.select { it.kind == "payout" && it.month_index == index }
      Month.new(index: index, due_on: cycle.due_on(index), recipient: cycle.recipient(index), rows: rows,
        pot_cents: rows.sum(&:round_paid_cents), paid_out_cents: payouts.select(&:confirmed?).sum(&:amount_cents),
        payout_waiting_cents: payouts.select(&:waiting?).sum(&:amount_cents), rules: cycle)
    end

    def months = cycle.month_indexes.map { month(it) }

    def savings_in_cents(member_id = nil)
      confirmed.select { it.kind == "contribution" && (member_id.nil? || it.member_id == member_id) }.sum(&:savings_cents)
    end

    def lendable_cents
      return 0 unless cycle.lending?
      repaid = confirmed.select { it.kind == "loan_repayment" }.sum(&:amount_cents)
      out = entries.select { it.kind == "loan_out" }.sum(&:amount_cents)
      savings_in_cents + repaid - out
    end

    # Round owed by member_id for each due month, keyed by month index.
    def round_owed_by_month(member_id, today = cycle.group.today)
      cycle.due_month_indexes(today).to_h { [ it, cycle.round_cents - part_cents(member_id, it, :round) ] }.select { |_, c| c.positive? }
    end

    def savings_owed_cents(member_id, today = cycle.group.today)
      cycle.due_month_indexes(today).sum { [ cycle.savings_cents - part_cents(member_id, it, :savings), 0 ].max }
    end

    def loans = @loans ||= cycle.loans.includes(:entries, :borrower_member).to_a
    def loans_for(member_id) = loans.select { it.borrower_member_id == member_id }

    # R32: her own position.
    def position(member, today = cycle.group.today)
      turn = cycle.turns.find { it.member_id == member.id }
      mine = ->(list) { list.select { it.kind == "contribution" && it.member_id == member.id }.sum(&:amount_cents) }
      due = cycle.due_month_indexes(today)
      round_owed, savings_owed = round_owed_by_month(member.id, today).values.sum, savings_owed_cents(member.id, today)
      clearing = pending.select { it.kind == "contribution" && it.member_id == member.id && due.include?(it.month_index) }
        .sum(&:amount_cents)
      Position.new(member: member, contributed_cents: mine.(confirmed), contributed_waiting_cents: mine.(waiting),
        contributed_disputed_cents: mine.(disputed), round_owed_cents: round_owed, savings_owed_cents: savings_owed,
        owed_clearing_cents: [ clearing, round_owed + savings_owed ].min,
        payout_month_index: turn&.month_index, payout_due_on: turn&.due_on,
        payout_received_cents: confirmed.select { it.kind == "payout" && it.member_id == member.id }.sum(&:amount_cents),
        loan_owed_cents: loans_for(member.id).select(&:open?).sum(&:remaining_cents),
        expected_share_out_cents: share_out(today).line_for(member)&.net_cents)
    end

    def share_out(today = cycle.group.today) = ShareOut.new(self, today)
  end
end
