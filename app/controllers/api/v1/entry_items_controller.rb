module Api
  module V1
    # What a spend bought (docs/api.md, "What we buy"). The spend itself is
    # untouched: these are records about it.
    #
    #   GET entries/:entry_id/items
    #   PUT entries/:entry_id/items   { items: [ { name, amount } ] } or { text: "tomatoes 2.50\nonions" }
    class EntryItemsController < HouseholdController
      before_action :set_entry

      def show = render_items

      def update
        items = if params[:items].is_a?(Array)
          params[:items].map { { name: it[:name], amount_cents: it[:amount].present? ? Money.parse(it[:amount].to_s) : nil } }
        else
          Catalogue::Itemise.parse(params[:text])
        end
        Catalogue::Itemise.call(entry: @entry, items: items)
        render_items
      rescue Catalogue::Error => e
        render_error(:unprocessable_entity, "cannot_itemise", e.message)
      end

      private
        def set_entry
          @entry = household.entries.where(kind: "spend").find(params[:entry_id])
        end

        def render_items
          lines = @entry.purchase_lines.includes(:product).order(:id)
          render_data(lines.map { serializer.purchase_line(it) }, meta: { count: lines.size })
        end
    end
  end
end
