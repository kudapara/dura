# "What we buy": the household's catalogue read back to it. How often each
# thing is bought and what it costs (index, show), what is due and what the
# next shop would cost (due), and where money could be saved (cuts). All of
# it is Catalogue::Stats over the household's own purchase lines; nothing
# here moves money. A product loads only through Current.household.
class ProductsController < ApplicationController
  PERIODS = { "month" => [ 30, "30 days" ], "quarter" => [ 90, "90 days" ], "year" => [ 365, "Year" ], "all" => [ nil, "All" ] }.freeze
  SORTS = { "spend" => "Most spent", "often" => "Most often", "name" => "A to Z" }.freeze

  before_action :set_product, only: %i[show update merge not_a_bill]
  before_action :set_stats

  def index
    @period = PERIODS.key?(params[:period]) ? params[:period] : "quarter"
    @sort = SORTS.key?(params[:sort]) ? params[:sort] : "spend"
    @aisle = params[:aisle] if Groceries::Aisles.valid?(params[:aisle])
    @range = range_for(@period)
    rows = @stats.products.select { it.times_in(@range).positive? }
    @aisles = rows.map { it.product.aisle }.uniq.sort_by { Groceries::Aisles::KEYS.index(it) }
    rows = rows.select { it.product.aisle == @aisle } if @aisle
    @rows = sort(rows)
    @coverage = @stats.coverage(@range) if @range
    @due = @stats.due.size
  end

  def show
    @all = @stats.for(@product)
    @product_stats = @all.find { it.currency_code == Current.household.currency_code } || @all.first
    @lines = @product.purchase_lines.includes(:entry).order(purchased_on: :desc, id: :desc).to_a
    @others = Current.household.products.where.not(id: @product.id).ordered.to_a
  end

  def update
    attrs = params.fetch(:product, {}).permit(:name, :necessity, :aisle).to_h
    attrs["necessity"] = attrs["necessity"].presence if attrs.key?("necessity")
    if @product.update(attrs)
      redirect_back_or_to product_path(@product), notice: "Saved.", status: :see_other
    else
      redirect_to product_path(@product), alert: @product.errors.full_messages.to_sentence, status: :see_other
    end
  end

  def merge
    into = Current.household.products.find(params[:into_id])
    Catalogue::Merge.call(from: @product, into: into)
    redirect_to product_path(into), status: :see_other,
      notice: "#{@product.name} is now part of #{into.name}. Later receipts will follow."
  rescue Catalogue::Error => e
    redirect_to product_path(@product), alert: e.message, status: :see_other
  end

  # What is due before the next month starts, what it would cost, and the
  # things bought so steadily they could be bills.
  def due
    household = Current.household
    @by = household.month_range.end.to_date
    @due = @stats.due(by: @by).select { it.stats.currency_code == household.currency_code }
    @total_cents = @due.sum(&:estimate_cents)
    @lists = household.grocery_lists.active.ordered.to_a
    @on_lists = GroceryItem.where(grocery_list_id: @lists.map(&:id)).open.pluck(:name)
    @envelope = GroceryList.default_envelope(household)
    @bill_suggestions = Catalogue::BillSuggestions.call(household, stats: @stats)
  end

  # The ticked due items go onto a shopping list: a plan, still not money.
  def add_due
    household = Current.household
    list = params[:list_id].present? ? household.grocery_lists.active.find(params[:list_id]) : household.grocery_lists.active.ordered.first
    list ||= household.grocery_lists.create!(name: "Groceries", created_by: Current.user, envelope: GroceryList.default_envelope(household))
    picked = household.products.where(id: Array(params[:product_ids])).ordered.to_a
    names = picked.map(&:name)
    return redirect_to(due_products_path, alert: "Tick what to add first.", status: :see_other) if names.empty?
    added, skipped = [], []
    names.each_slice(Groceries::AddItems::MAX) do |batch|
      a, s = Groceries::AddItems.call(list: list, user: Current.user, items: batch.map { { name: it } })
      added.concat(a)
      skipped.concat(s)
    end
    estimate_from_purchases(added, picked)
    notice = "Added #{pluralize_items(added.size)} to #{list.name}."
    notice += " #{skipped.size} already on it." if skipped.any?
    redirect_to grocery_list_path(list), notice: notice, status: :see_other
  rescue Groceries::Error => e
    redirect_to due_products_path, alert: e.message, status: :see_other
  end

  def not_a_bill
    Current.household.bill_suggestion_dismissals.create_or_find_by!(product: @product)
    redirect_to due_products_path, notice: "Okay, #{@product.name} won't be suggested as a bill again.", status: :see_other
  end

  def cuts
    @range = range_for("quarter")
    @coverage = @stats.coverage(@range)
    @nice = @stats.nice_to_haves
    @rises = @stats.savings("rise")
    @shops = @stats.savings("shop")
    @packs = @stats.savings("pack")
    @untagged = @stats.products.select { it.necessity.nil? && it.monthly_cents.positive? }.first(8)
  end

  private
    def set_product
      @product = Current.household.products.find(params[:id])
    end

    def set_stats
      @stats = Catalogue::Stats.new(Current.household)
    end

    def range_for(period)
      days = PERIODS.fetch(period).first
      days && ((@stats.today - days + 1)..@stats.today)
    end

    def sort(rows)
      case @sort
      when "often" then rows.sort_by { [ -it.times_in(@range), it.product.name ] }
      when "name" then rows.sort_by { it.product.name.downcase }
      else rows.sort_by { [ -it.total_cents(@range), it.product.name ] }
      end
    end

    # An item the receipts gave no estimate for gets the usual price of its
    # purchases, so the list's total matches the drafted shop.
    def estimate_from_purchases(items, products)
      usual = products.to_h { |product| [ product.name, @stats.for(product).first&.typical_cents ] }
      items.each do |item|
        next if item.estimate? || usual[item.name].nil?
        item.update!(estimate_cents: usual[item.name], estimate_source: "history")
      end
    end

    def pluralize_items(count) = count == 1 ? "1 item" : "#{count} items"
end
