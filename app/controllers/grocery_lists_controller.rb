# Shared shopping lists on the web: the lists, one list grouped by aisle, and
# its settings. A list is a plan, never money: finishing the shop goes through
# GroceryLists::FinishesController (a normal spend). Everything loads through
# Current.household, so another household's id is a 404.
class GroceryListsController < ApplicationController
  before_action :set_list, only: %i[show edit update archive clear]

  rescue_from Groceries::Error do |error|
    redirect_back_or_to(@list ? grocery_list_path(@list) : grocery_lists_path, alert: error.message, status: :see_other)
  end

  def index
    @lists = Current.household.grocery_lists.active.includes(:envelope).ordered.to_a
    @snapshot = Ledger::Snapshot.new(Current.household)
  end

  def show
    @summary = Groceries::Summary.new(@list)
  end

  def new
    @list = Current.household.grocery_lists.new(name: Current.household.grocery_lists.active.exists? ? nil : "Groceries",
      envelope: GroceryList.default_envelope(Current.household))
    prepare_form
  end

  def create
    @list = Current.household.grocery_lists.new(list_params.merge(created_by: Current.user))
    if @list.save
      redirect_to grocery_list_path(@list), notice: "#{@list.name} is ready. Add what you need.", status: :see_other
    else
      prepare_form
      render :new, status: :unprocessable_entity
    end
  end

  def edit = prepare_form

  def update
    if @list.update(list_params)
      Groceries::Broadcaster.after_commit(@list)
      redirect_to grocery_list_path(@list), notice: "Saved.", status: :see_other
    else
      prepare_form
      render :edit, status: :unprocessable_entity
    end
  end

  # Archive, never delete: bought items keep pointing at their spends.
  def archive
    @list.update!(archived_at: Time.current)
    redirect_to grocery_lists_path, notice: "#{@list.name} archived.", status: :see_other
  end

  # Ticked items off the list, no spend (the shop is already recorded).
  def clear
    count = Groceries::ClearTicked.call(list: @list, user: Current.user)
    redirect_to grocery_list_path(@list), notice: "Cleared #{count} ticked #{"item".pluralize(count)}. No spend was recorded.",
      status: :see_other
  end

  private
    def set_list
      @list = Current.household.grocery_lists.find(params[:id])
    end

    # The envelope id is resolved through the household (404 otherwise).
    def list_params
      permitted = params.require(:grocery_list).permit(:name, :envelope_id)
      if permitted[:envelope_id].present?
        permitted[:envelope_id] = Current.household.envelopes.spendable.find(permitted[:envelope_id]).id
      end
      permitted
    end

    def prepare_form
      @snapshot = Ledger::Snapshot.new(Current.household)
      @envelopes = @snapshot.spendable
    end
end
