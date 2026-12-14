module Groceries
  # Several things onto one list at once (the coach's drafted card). Each goes
  # through Groceries::AddItem, so aisles, estimates and validation are the
  # same as typing them in; anything already open on the list (ticked or not)
  # is left off rather than added twice. The list row is locked, so two
  # confirms at once can't both add the same item. All or nothing: run it in
  # a transaction and one bad item adds none. One broadcast for the list.
  # Returns [added items, names skipped].
  class AddItems
    MAX = 20

    def self.call(...) = new(...).call

    # items: [{ name:, quantity: }] (string or symbol keys).
    def initialize(list:, user:, items:)
      @list = list
      @user = user
      @items = Array(items).map { it.to_h.symbolize_keys }
    end

    def call
      raise Groceries::Error, "That list is archived." if @list.archived?
      raise Groceries::Error, "Add at most #{MAX} items at a time." if @items.size > MAX

      added, skipped = [], []
      ApplicationRecord.transaction do
        @list.lock!
        on_list = @list.items.open.pluck(:name)
        history = PriceHistory.new(@list.household)
        @items.each do |item|
          name = item[:name].to_s.squish
          if (on_list + added.map(&:name)).any? { Matcher.same_item?(it, name) }
            skipped << name
            next
          end
          added << AddItem.call(list: @list, user: @user, name: name, quantity: item[:quantity],
            broadcast: false, price_history: history)
        end
      end
      if added.any?
        what = added.size == 1 ? added.first.name.truncate(40) : "#{added.size} items"
        Broadcaster.after_commit(@list, actor: @user, message: "added #{what} to #{@list.name}")
      end
      [ added, skipped ]
    end
  end
end
