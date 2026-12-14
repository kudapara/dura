module Api
  module V1
    # Shopping lists over the API: the lists, one list with its open items,
    # finish (an ordinary spend through Groceries::FinishShop and
    # Ledger::RecordSpend) and clear. Lists are a plan; nothing else here
    # moves money.
    class GroceryListsController < HouseholdController
      before_action :set_list, only: %i[show update destroy finish clear]

      def index
        lists = household.grocery_lists.includes(:envelope).ordered
        lists = lists.active unless params[:include_archived].to_s == "true"
        render_data(lists.map { grocery.list(it) })
      end

      def show
        render_data(grocery.list(@list, items: true))
      end

      def create
        envelope_id = params.key?(:envelope_id) ? envelope_id_param(:envelope_id) : GroceryList.default_envelope(household)&.id
        list = household.grocery_lists.create!(name: params.require(:name), envelope_id: envelope_id, created_by: Current.user)
        render_data(grocery.list(list, items: true), status: :created)
      end

      def update
        changes = {}
        changes[:name] = params[:name] if params.key?(:name)
        changes[:envelope_id] = envelope_id_param(:envelope_id) if params.key?(:envelope_id)
        @list.update!(changes)
        Groceries::Broadcaster.after_commit(@list)
        render_data(grocery.list(@list, items: true))
      end

      # Archive, never delete: bought items keep pointing at their spends.
      def destroy
        @list.update!(archived_at: @list.archived_at || Time.current)
        render_data(grocery.list(@list))
      end

      # The ticked items as one spend. amount defaults to the sum of their
      # estimates, but only when every ticked item has one.
      def finish
        amount = cents_param(:amount) || default_amount!
        entry = Groceries::FinishShop.call(list: @list, user: Current.user, amount_cents: amount,
          budget_envelope_id: envelope_id_param(:envelope_id), cash_envelope_id: envelope_id_param(:paid_from_envelope_id),
          note: params[:note], occurred_at: occurred_at_param)
        render_write(entry, extra: { list: GrocerySerializer.new(household).list(@list.reload, items: true) })
      end

      # The ticked items off the list without a spend.
      def clear
        count = Groceries::ClearTicked.call(list: @list, user: Current.user)
        render_data(grocery.list(@list.reload, items: true), meta: { cleared: count })
      end

      private
        def set_list
          @list = household.grocery_lists.includes(:envelope).find(params[:id])
        end

        def grocery = @grocery ||= GrocerySerializer.new(household)

        def default_amount!
          ticked = @list.items.open.ticked.to_a
          raise Groceries::Error, "Tick what you bought first." if ticked.empty?
          if ticked.any? { !it.estimate? }
            raise Api::BadRequest, "Some ticked items have no estimate: send amount (what you paid)."
          end
          ticked.sum(&:estimate_cents)
        end
    end
  end
end
