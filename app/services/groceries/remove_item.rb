module Groceries
  # Take an item off the list before it is bought. Bought items stay as the
  # list's history (they point at the spend that paid for them).
  class RemoveItem
    def self.call(item:)
      raise Groceries::Error, "That one was already bought, so it stays in the history." if item.done?
      list = item.grocery_list
      item.destroy!
      Broadcaster.after_commit(list)
      item
    end
  end
end
