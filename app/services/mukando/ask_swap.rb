module Mukando
  # R39 / M6: two members swap payout months when both agree. One asks, the
  # other accepts (or declines); the asker can cancel while it waits. Months
  # whose pot has a payout recorded can't move. People only: no agent
  # approves a swap (M15).
  class AskSwap < Base
    attr_reader :group, :user

    def initialize(group:, user:, with_member_id:)
      @group, @user, @with_member_id = group, user, with_member_id
    end

    private
      def perform
        cycle = open_cycle!
        raise Error, "You aren't part of this cycle." unless cycle.participant?(actor)
        other = participant!(cycle, @with_member_id)
        raise Error, "Pick another member." if other.id == actor.id
        SwapRules.movable!(cycle, actor, other)
        if cycle.swaps.pending.where(asked_by_member: [ actor, other ], with_member: [ actor, other ]).exists?
          raise Error, "You've already asked #{other.display_name} about swapping."
        end
        cycle.swaps.create!(asked_by_member: actor, with_member: other).tap { |swap| tell(:mukando_swap_offered, swap) }
      end
  end
end
