module Groceries
  # A price estimate for an item from the household's own past: the lines of
  # its confirmed receipt scans (receipt_scan_items). Only this household's
  # rows are read. The answer is the median of the latest few matching line
  # amounts, or nil. Always shown as an estimate, never as a quote.
  class PriceHistory
    LOOKBACK = 400
    SAMPLES = 5

    def initialize(household)
      @household = household
    end

    def estimate_cents(name)
      amounts = lines.select { |line_name, _| Matcher.match?(name, line_name) }.first(SAMPLES).map(&:last)
      return nil if amounts.empty?
      sorted = amounts.sort
      mid = sorted.size / 2
      sorted.size.odd? ? sorted[mid] : ((sorted[mid - 1] + sorted[mid]) / 2.0).round
    end

    private
      # Newest first: [name, amount_cents] of positive lines on confirmed scans.
      def lines
        @lines ||= ReceiptScanItem.joins(:receipt_scan)
          .where(receipt_scans: { household_id: @household.id, status: "confirmed" })
          .where("receipt_scan_items.amount_cents > 0")
          .order("receipt_scans.confirmed_at DESC NULLS LAST, receipt_scan_items.id DESC")
          .limit(LOOKBACK).pluck(:name, :amount_cents)
      end
  end
end
