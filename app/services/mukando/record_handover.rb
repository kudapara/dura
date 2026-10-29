module Mukando
  # F4 / R31 / AE7: money moves from one location to another. Both
  # custodians confirm; until both have, neither balance changes.
  class RecordHandover < Base
    attr_reader :group, :user

    def initialize(group:, user:, from_location_id:, to_location_id:, amount_cents:, occurred_on: nil, note: nil)
      @group, @user = group, user
      @from_id, @to_id, @amount_cents = from_location_id, to_location_id, amount_cents
      @occurred_on, @note = occurred_on, note
    end

    private
      def perform
        keeper!
        cycle = group.latest_cycle or raise Error, "#{group.name} has no money recorded yet."
        from, to = location!(@from_id), location!(@to_id)
        raise Error, "Pick two different places." if from.id == to.id
        amount = amount!(@amount_cents)
        covers!(from, amount)
        # C-6: money can be moved away from a member who withdrew (settling
        # custody), never to her.
        active_member!(from.holder_member_id, settling: true)
        active_member!(to.holder_member_id)
        holders = [ from.holder_member, to.holder_member ]
        record!(involved: holders, kind: "handover", cycle: cycle, amount_cents: amount, from_location: from,
          to_location: to, occurred_on: date!(@occurred_on), note: @note)
      end
  end
end
