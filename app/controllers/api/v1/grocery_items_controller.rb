module Api
  module V1
    # Items on a shopping list: add (aisle suggested and estimate prefilled
    # from the household's own receipts when not given), edit, remove, claim
    # ("I'll get this") and tick. Every change reaches members' open lists live.
    class GroceryItemsController < HouseholdController
      before_action :set_list
      before_action :set_item, except: %i[index create]

      def index
        items = params[:include_done].to_s == "true" ? @list.items : @list.items.open
        render_data(items.includes(:added_by, :claimed_by, :ticked_by).ordered.map { grocery.item(it) })
      end

      def create
        estimate = params.key?(:estimate_cents) || params.key?(:estimate) ? estimate_param : nil
        item = Groceries::AddItem.call(list: @list, user: Current.user, name: params.require(:name),
          quantity: params[:quantity], aisle: params[:aisle], estimate: estimate)
        render_data(grocery.item(item), status: :created)
      end

      def update
        attributes = params.permit(:name, :quantity, :aisle).to_h
        attributes[:estimate] = estimate_param if params.key?(:estimate_cents) || params.key?(:estimate)
        Groceries::EditItem.call(item: @item, attributes: attributes)
        render_data(grocery.item(@item))
      end

      def destroy
        Groceries::RemoveItem.call(item: @item)
        render_data(grocery.item(@item))
      end

      def claim = act { Groceries::Claim.call(item: @item, user: Current.user, claim: true) }
      def unclaim = act { Groceries::Claim.call(item: @item, user: Current.user, claim: false) }
      def tick = act { Groceries::Tick.call(item: @item, user: Current.user, tick: true) }
      def untick = act { Groceries::Tick.call(item: @item, user: Current.user, tick: false) }

      private
        def set_list
          @list = household.grocery_lists.find(params[:grocery_list_id])
        end

        def set_item
          @item = @list.items.find(params[:id])
        end

        def grocery = @grocery ||= GrocerySerializer.new(household)

        def act
          yield
          render_data(grocery.item(@item.reload))
        end

        # "" or null clears it; otherwise currency units or *_cents.
        def estimate_param
          raw = params.key?(:estimate_cents) ? params[:estimate_cents] : params[:estimate]
          return "" if raw.nil? || raw == ""
          cents = cents_param(:estimate)
          raise Api::BadRequest, "estimate can't be negative." if cents.negative?
          cents
        end
    end
  end
end
