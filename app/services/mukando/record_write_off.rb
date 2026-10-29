module Mukando
  # M19: the way out of a negative share-out line other than her paying it.
  # The keeper records a write-off of what a member still owes; EVERY other
  # active member of the cycle confirms it, the same as any entry (a group
  # agreement, not the keeper's alone; no fines, C-3). Once all have, the
  # amount comes off the others' share-out lines in proportion to them, by
  # largest remainder (ShareOut). It moves no money and names no location.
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
        others = group.book.cycle(cycle).participants.reject { it.id == member.id }
        record!(involved: others, kind: "write_off", cycle: cycle, member: member, amount_cents: amount, note: @note)
      end
  end
end
