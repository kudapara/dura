# Add or remove receipt files on a recorded spend (Receipts::EntryFiles).
# Files arrive as direct uploads (signed blob ids).
class EntryReceiptsController < ApplicationController
  def create
    files = Receipts::EntryFiles.new(household: Current.household, user: Current.user, entry_id: params[:entry_id])
    files.add(Array(params[:signed_ids]))
    respond(files.entry, notice: "Receipt added.")
  rescue Ledger::Error => e
    respond(Current.household.entries.find(params[:entry_id]), alert: e.message, status: :unprocessable_entity)
  end

  def destroy
    files = Receipts::EntryFiles.new(household: Current.household, user: Current.user, entry_id: params[:entry_id])
    files.remove(params[:id])
    respond(files.entry, notice: "Receipt removed.")
  rescue Ledger::Error => e
    respond(Current.household.entries.find(params[:entry_id]), alert: e.message, status: :unprocessable_entity)
  end

  private
    def respond(entry, status: :see_other, **flash_message)
      if request.format.json?
        body = flash_message[:alert] ? { error: flash_message[:alert] } : { url: entry_path(entry), count: entry.receipts.count }
        render json: body, status: status == :see_other ? :ok : status
      else
        flash[:alert] = flash_message[:alert] if flash_message[:alert]
        redirect_to entry_path(entry), status: :see_other
      end
    end
end
