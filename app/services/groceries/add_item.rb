module Groceries
  # Put something on a list. The aisle is suggested from the name when none
  # is given (Groceries::Aisles), and a blank estimate is prefilled from the
  # household's own confirmed receipts (Groceries::PriceHistory) when a
  # similar line is found. Nothing touches the ledger.
  class AddItem
    def self.call(...) = new(...).call

    def initialize(list:, user:, name:, quantity: nil, aisle: nil, estimate: nil)
      @list = list
      @user = user
      @name = name
      @quantity = quantity
      @aisle = aisle.presence
      @estimate = estimate
    end

    def call
      raise Groceries::Error, "That list is archived." if @list.archived?
      raise Groceries::Error, "Pick an aisle from the list." if @aisle && !Aisles.valid?(@aisle)

      item = @list.items.new(household: @list.household, added_by: @user, name: @name, quantity: @quantity)
      item.aisle = @aisle || Aisles.suggest(item.name)
      item.estimate = @estimate unless @estimate.nil?
      if item.estimate_cents.nil? && item.name.present?
        if (cents = PriceHistory.new(@list.household).estimate_cents(item.name))
          item.estimate_cents = cents
          item.estimate_source = "history"
        end
      end
      item.save!
      Broadcaster.after_commit(@list, actor: @user, message: "added #{item.name.truncate(40)} to #{@list.name}")
      item
    end
  end
end
