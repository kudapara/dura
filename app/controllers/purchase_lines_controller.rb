# "This isn't that": move one purchase line to the item it really was
# (Catalogue::MoveLine). The line loads through the household's product.
class PurchaseLinesController < ApplicationController
  before_action :set_line

  def edit
  end

  def update
    product = Catalogue::MoveLine.call(line: @line, name: params.dig(:line, :name))
    redirect_to product_path(product), notice: "Moved to #{product.name}.", status: :see_other
  rescue Catalogue::Error, ActiveRecord::RecordInvalid => e
    @error = e.is_a?(Catalogue::Error) ? e.message : "That name is too long."
    render :edit, status: :unprocessable_entity
  end

  private
    def set_line
      @product = Current.household.products.find(params[:product_id])
      @line = @product.purchase_lines.find(params[:id])
    end
end
