# Receipts are only ever served here: tenancy-checked, then a redirect to a
# 5-minute signed URL. There are no public or permanent blob URLs (PRD §4.2).
# `file` picks one of the entry's receipt files (attachment id; default the
# first). Images are served as stripped WebP variants (no EXIF location;
# HEIC becomes viewable); PDFs as they are.
class ReceiptsController < ApplicationController
  include ActiveStorage::SetCurrent

  def show
    entry = Current.household.entries.find(params[:id])
    attachments = entry.receipts_attachments.includes(:blob).order(:id)
    attachment = params[:file].present? ? attachments.find(params[:file]) : attachments.first
    raise ActiveRecord::RecordNotFound unless attachment

    file = if attachment.variable? && Receipts::Media.image?(attachment.blob.content_type)
      attachment.variant(params[:variant] == "thumb" ? :thumb : :full).processed
    else
      attachment
    end
    response.headers["Cache-Control"] = "private, no-store"
    redirect_to file.url(expires_in: 5.minutes, disposition: :inline), allow_other_host: true
  end
end
