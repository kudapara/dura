module Mukando
  # A month whose pot has a payout recorded can't move (M6).
  module SwapRules
    def self.movable!(cycle, *members)
      payouts = cycle.entries.standing.where(kind: "payout")
      members.each do |member|
        turn = cycle.turns.find_by!(member: member)
        next unless payouts.where(month_index: turn.month_index).exists?
        raise Error, "#{member.display_name}'s month has already been paid out."
      end
    end
  end
end
