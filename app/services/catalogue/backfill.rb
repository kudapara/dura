module Catalogue
  # Purchase lines for every confirmed receipt that has none yet: the receipts
  # from before the catalogue, and any whose lines failed to record.
  class Backfill
    def self.call(household: nil)
      scans = ReceiptScan.where(status: "confirmed").where.not(id: PurchaseLine.where.not(receipt_scan_id: nil).select(:receipt_scan_id))
      scans = scans.where(household_id: household.id) if household
      count = 0
      scans.find_each do |scan|
        count += RecordReceipt.call(scan).size
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { receipt_scan_id: scan.id })
      end
      count
    end
  end
end
