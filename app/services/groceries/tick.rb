module Groceries
  # Tick an item into the trolley (or untick it), with who and when. Ticking
  # moves no money: the spend is recorded when the shop is finished.
  class Tick
    def self.call(item:, user:, tick: true)
      item.with_lock do
        raise Groceries::Error, "That one was already bought." if item.done?
        if tick
          item.update!(ticked_by: user, ticked_at: Time.current) unless item.ticked?
        else
          item.update!(ticked_by: nil, ticked_at: nil, receipt_scan: nil)
        end
      end
      Broadcaster.after_commit(item.grocery_list, actor: (user if tick), message: ("got #{item.name.truncate(40)}" if tick))
      item
    end
  end
end
