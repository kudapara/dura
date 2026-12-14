module Groceries
  # "I'll get this": one member says they are buying an item, so nobody else
  # buys it too. The row is locked, so two people tapping at once can't both
  # win. Only the person who claimed it can unclaim it; anyone can still tick
  # it if they bought it after all.
  class Claim
    def self.call(item:, user:, claim: true)
      item.with_lock do
        raise Groceries::Error, "That one was already bought." if item.done?
        if claim
          if item.claimed? && item.claimed_by_id != user.id
            raise Groceries::Error, "#{item.claimed_by.display_name} is already getting this."
          end
          item.update!(claimed_by: user, claimed_at: item.claimed_at || Time.current) unless item.claimed_by_id == user.id
        elsif item.claimed?
          if item.claimed_by_id != user.id
            raise Groceries::Error, "Only #{item.claimed_by.display_name} can unclaim this."
          end
          item.update!(claimed_by: nil, claimed_at: nil)
        end
      end
      message = claim ? "is getting #{item.name.truncate(40)}" : "can't get #{item.name.truncate(40)} after all"
      Broadcaster.after_commit(item.grocery_list, actor: user, message: message)
      item
    end
  end
end
