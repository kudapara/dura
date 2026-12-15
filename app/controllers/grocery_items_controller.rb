# Items on a shopping list: add, edit, remove, "I'll get this" and tick.
# Writes go through Groceries::* services, which broadcast the list to every
# member's open copy. The acting member gets the same parts back as Turbo
# Streams (or a redirect without Turbo).
class GroceryItemsController < ApplicationController
  before_action :set_list
  before_action :set_item, except: :create

  rescue_from Groceries::Error do |error|
    respond_to_change(alert: error.message)
  end

  def create
    item_params = params.require(:item).permit(:name, :quantity, :aisle, :estimate)
    Groceries::AddItem.call(list: @list, user: Current.user, name: item_params[:name], quantity: item_params[:quantity],
      aisle: item_params[:aisle], estimate: item_params[:estimate])
    respond_to_change(added: true)
  rescue ActiveRecord::RecordInvalid => e
    respond_to_change(alert: e.record.errors.full_messages.to_sentence)
  end

  def edit; end

  def update
    Groceries::EditItem.call(item: @item, attributes: params.require(:item).permit(:name, :quantity, :aisle, :estimate))
    redirect_to grocery_list_path(@list), status: :see_other
  rescue ActiveRecord::RecordInvalid
    @error = @item.errors.full_messages.to_sentence
    render :edit, status: :unprocessable_entity
  end

  def destroy
    Groceries::RemoveItem.call(item: @item)
    respond_to_change
  end

  def claim = act { Groceries::Claim.call(item: @item, user: Current.user, claim: true) }
  def unclaim = act { Groceries::Claim.call(item: @item, user: Current.user, claim: false) }
  def tick = act { Groceries::Tick.call(item: @item, user: Current.user, tick: true) }
  def untick = act { Groceries::Tick.call(item: @item, user: Current.user, tick: false) }

  private
    def set_list
      @list = Current.household.grocery_lists.find(params[:grocery_list_id])
    end

    def set_item
      @item = @list.items.find(params[:id])
    end

    def act
      yield
      respond_to_change
    end

    def respond_to_change(alert: nil, added: false)
      respond_to do |format|
        format.turbo_stream do
          @list.reload
          @summary = Groceries::Summary.new(@list)
          @alert = alert
          @added = added
          render "grocery_items/change", status: alert ? :unprocessable_entity : :ok
        end
        format.html do
          redirect_to grocery_list_path(@list), alert: alert, status: :see_other
        end
      end
    end
end
