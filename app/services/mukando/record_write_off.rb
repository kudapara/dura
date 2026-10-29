module Mukando
  # M19 / M21: the way out of a negative share-out line other than her
  # paying it. The keeper records a write-off of what a member still owes.
  # The members who bear a part of it (ShareOut#write_off_bearers: round
  # money owed to a member comes off that member's line; a loan the pool
  # can't get back comes off the other positive lines) confirm it, the same as
  # any entry; the keeper's own is implicit and the owing member is never
  # asked (no fines, C-3). It moves no money and names no location.
  #
  # From the cycle's last day (when the share-out is worked out), for the
  # whole of what she still owes less any write-off already recorded. A
  # dispute is corrected the usual way: the keeper reverses it.
  class RecordWriteOff < Base
    attr_reader :group, :user

    def initialize(group:, user:, member_id:, note: nil)
      @group, @user, @member_id, @note = group, user, member_id, note
    end

    private
      def perform
        keeper!
        cycle = open_cycle!
        raise Error, "A write-off can be recorded from #{Mukando.format_date(cycle.ends_on)}, when the share-out is worked out." if today < cycle.ends_on
        # C-6: her share-out settles the cycle, so a member who withdrew can be named.
        member = participant!(cycle, @member_id, settling: true)
        share_out = group.book.cycle(cycle).share_out(today)
        amount = share_out.write_off_room_cents(member)
        raise Error, "#{member.display_name} doesn't owe anything at the share-out." unless amount.positive?
        bearers = share_out.write_off_bearers(member, amount)
        if bearers.values.sum < amount
          raise Error, "Nobody's share-out is large enough to take #{fmt(amount)} off it, so the pool can't let it go."
        end
        involved = share_out.cycle_book.participants.select { bearers.key?(it.id) }
        record!(involved: involved, kind: "write_off", cycle: cycle, member: member, amount_cents: amount, note: @note)
      end
  end
end
