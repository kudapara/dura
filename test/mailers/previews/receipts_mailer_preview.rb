# Preview at /rails/mailers. Built from the dev database; nothing is saved.
class ReceiptsMailerPreview < ActionMailer::Preview
  def read
    ReceiptsMailer.read(ReceiptScan.where(status: %w[ready confirmed]).where.associated(:items).last || ReceiptScan.last)
  end

  def read_failed
    scan = ReceiptScan.last.dup
    scan.id = ReceiptScan.last.id
    scan.status = "failed"
    scan.error = "That photo was too blurry to read. Try again in better light, or enter the spend by hand."
    ReceiptsMailer.read(scan)
  end
end
