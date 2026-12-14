# Regenerates the member's private receipts address; the old one stops working.
class ReceiptAddressesController < ApplicationController
  def create
    current_membership.regenerate_receipt_email_token!
    redirect_to settings_section_path("household", anchor: "receipts"), notice: "New receipts address made. The old one no longer works.", status: :see_other
  end
end
