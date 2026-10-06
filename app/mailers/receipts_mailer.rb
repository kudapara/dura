class ReceiptsMailer < ApplicationMailer
  # Reply to a forwarded receipt once it has been read, with a link to check
  # and confirm it. Goes to the member who owns the forwarding address.
  def read(scan)
    @scan = scan
    @household = scan.household
    @summary = Receipts::Notifier.summary(scan)
    @items = scan.items.to_a
    @envelope_names = @household.envelopes.where(id: @items.filter_map(&:envelope_id)).pluck(:id, :name).to_h
    @url = receipt_scan_url(scan)
    subject = scan.failed? ? "We couldn't read that receipt" : "#{scan.title} is ready to confirm"
    mail to: scan.user.email_address, subject: subject
  end
end
