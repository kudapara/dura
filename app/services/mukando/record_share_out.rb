module Mukando
  # Re-recording a share-out line after the keeper reversed a disputed one
  # (R24 on a closed cycle). Never more than the finalised line, less what
  # still stands for her.
  class RecordShareOut < Base
    attr_reader :group, :user

    def initialize(group:, user:, cycle:, member_id:, location_id:, amount_cents:, note: nil)
      @group, @user, @cycle = group, user, cycle
      @member_id, @location_id, @amount_cents, @note = member_id, location_id, amount_cents, note
    end

    private
      def perform
        keeper!
        @cycle.reload
        raise Error, "This cycle's share-out hasn't been finalised." unless @cycle.closed? && @cycle.share_out
        member = active_member!(@member_id, settling: true)
        line = @cycle.share_out["lines"].find { it["member_id"] == member.id }
        recorded = @cycle.entries.standing.where(kind: "share_out", member: member).sum(:amount_cents)
        left = line.to_h.fetch("net_cents", 0) - recorded
        amount = amount!(@amount_cents)
        raise Error, "#{member.display_name}'s share-out has #{fmt([ left, 0 ].max)} not yet recorded." if amount > left
        location = location!(@location_id)
        covers!(location, amount)
        record!(involved: [ member ], kind: "share_out", cycle: @cycle, member: member, amount_cents: amount,
          from_location: location, note: @note)
      end
  end
end
