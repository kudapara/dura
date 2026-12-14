module Groceries
  # Take the ticked items off the list without recording a spend: for when
  # the shop is already in the ledger (a confirmed receipt scan, say). Nothing
  # touches the ledger.
  class ClearTicked
    def self.call(list:, user:)
      count = 0
      ApplicationRecord.transaction do
        list.lock!
        count = list.items.open.ticked.update_all(done_at: Time.current, updated_at: Time.current)
        raise Groceries::Error, "Nothing is ticked." if count.zero?
      end
      Broadcaster.after_commit(list, actor: user, message: "cleared the ticked items from #{list.name}")
      count
    end
  end
end
