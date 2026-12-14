module Groceries
  # After a receipt scan is confirmed, tick the open, unticked items of the
  # household's active lists that a confirmed line clearly names (every
  # meaningful word of the item is in the line, Groceries::Matcher). It only
  # ticks: nothing is finished, cleared or recorded, so a wrong tick is one
  # tap to undo, and the receipt's own spends are already in the ledger.
  class TickFromReceipt
    def self.call(scan:, user:)
      lines = scan.items.map(&:name)
      return [] if lines.empty?
      household = scan.household
      ticked = []
      lists = household.grocery_lists.active.to_a
      lists.each do |list|
        list.items.open.unticked.each do |item|
          next unless lines.any? { |line| Matcher.match?(item.name, line) }
          item.update!(ticked_by: user, ticked_at: Time.current, receipt_scan: scan)
          ticked << item
        end
      end
      ticked.map(&:grocery_list).uniq.each do |list|
        Broadcaster.after_commit(list, actor: user, message: "ticked #{list.name} items from a receipt")
      end
      ticked
    end
  end
end
