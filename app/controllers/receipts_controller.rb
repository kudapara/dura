# Receipts are only ever served here: tenancy-checked, then a redirect to a
# 5-minute signed URL. There are no public or permanent blob URLs (PRD §4.2).
class ReceiptsController < ApplicationController
  include ActiveStorage::SetCurrent

  def show
    entry = Current.household.entries.find(params[:id])
    raise ActiveRecord::RecordNotFound unless entry.receipt.attached?

    file = case params[:variant]
    when "thumb" then entry.receipt.variant(:thumb).processed
    when "full" then entry.receipt.variant(:full).processed
    else entry.receipt
    end
    response.headers["Cache-Control"] = "private, no-store"
    redirect_to file.url(expires_in: 5.minutes, disposition: :inline), allow_other_host: true
  end
end
