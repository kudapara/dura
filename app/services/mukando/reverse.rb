module Mukando
  # R24 / D-8 / M4: the keeper corrects an entry by reversing it and then
  # recording the right one. Nothing is edited in place: the original keeps
  # its row (status 'reversed') and a 'reversal' entry records who undid it,
  # when and why. A reversal moves no money of its own: the original simply
  # stops counting.
  #
  # Refused when it would leave the book impossible: money that has already
  # left a location, a month's pot already paid out, savings already lent,
  # or a loan that has repayments (reverse those first). On a closed cycle
  # only a share-out line can be reversed (and re-recorded with
  # RecordShareOut), to settle a disputed share-out.
  class Reverse < Base
    attr_reader :group, :user

    def initialize(entry:, user:, note: nil)
      @entry, @user, @note = entry, user, note
      @group = entry.group
    end

    private
      def perform
        keeper!
        @entry.lock!
        raise Error, "A reversal can't be reversed. Record the entry again instead." if @entry.reversal?
        raise Error, "This entry was already reversed." if @entry.reversed?
        cycle = @entry.cycle
        raise Error, "This cycle is closed." if cycle.closed? && @entry.kind != "share_out"
        if @entry.kind == "loan_out" && @entry.loan.entries.standing.where(kind: "loan_repayment").exists?
          raise Error, "Reverse this loan's repayments first."
        end
        still_possible!(cycle)

        reversal = group.entries.create!(kind: "reversal", status: "confirmed", cycle: cycle, member: @entry.member,
          amount_cents: @entry.amount_cents, reverses: @entry, recorded_by_member: actor, occurred_on: today, note: @note)
        @entry.update!(status: "reversed")
        reversal
      end

      def still_possible!(cycle)
        book = group.book
        book.entries.reject! { it.id == @entry.id }
        if cycle.open?
          cycle_book = book.cycle(cycle)
          cycle.month_indexes.each do |i|
            raise Error, "Month #{i + 1}'s pot was already paid out. Reverse the payout first." if cycle_book.month(i).left_cents.negative?
          end
          raise Error, "These savings have been lent out. Reverse the loan first." if cycle.lending? && cycle_book.lendable_cents.negative?
        end
        group.locations.each do |location|
          next unless book.available_cents(location).negative?
          raise Error, "Money from this entry has already left #{location.label}. Reverse that first."
        end
      end
  end
end
