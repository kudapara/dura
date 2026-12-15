# Preview at /rails/mailers. Uses the newest real scan when there is one,
# otherwise an unsaved sample; nothing is saved.
class ReceiptsMailerPreview < ActionMailer::Preview
  def read
    ReceiptsMailer.read(ReceiptScan.where(status: %w[ready confirmed]).where.associated(:items).last || sample)
  end

  def read_failed
    scan = sample
    scan.status = "failed"
    scan.error = "That photo was too blurry to read. Try again in better light, or enter the spend by hand."
    ReceiptsMailer.read(scan)
  end

  private
    def sample
      household = Household.shared.first || Household.first
      groceries, airtime = household.envelopes.order(:position).first(2)
      scan = ReceiptScan.new(id: 0, household: household, user: household.users.order(:id).first, status: "ready",
        merchant: "OK Mart", purchased_on: household.today)
      [ [ "White bread", 120, groceries ], [ "Cooking oil 2L", 450, groceries ], [ "Airtime voucher", 300, airtime ] ].each_with_index do |(name, cents, envelope), i|
        scan.items.build(name: name, amount_cents: cents, envelope: envelope, position: i)
      end
      scan
    end
end
