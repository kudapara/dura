# "What was this spend?": a member lists what a spend bought, one item a
# line, with an amount where they know it (Catalogue::Itemise). The spend
# itself is untouched.
class EntryItemsController < ApplicationController
  before_action :set_entry

  def edit
    @text = @entry.purchase_lines.where(source: "manual").order(:id).map do |line|
      line.estimated ? line.name : "#{line.name} #{Money.to_input(line.amount_cents)}"
    end.join("\n")
  end

  def update
    @text = params.dig(:items, :text).to_s
    lines = Catalogue::Itemise.call(entry: @entry, items: Catalogue::Itemise.parse(@text))
    redirect_to entries_path, status: :see_other,
      notice: lines.any? ? "Listed #{lines.size} #{"item".pluralize(lines.size)} on that spend." : "Cleared the items on that spend."
  rescue Catalogue::Error => e
    @error = e.message
    render :edit, status: :unprocessable_entity
  end

  private
    def set_entry
      @entry = Current.household.entries.where(kind: "spend").find(params[:entry_id])
    end
end
