module Receipts
  # Reads one scan in the background, then pushes the result to whoever is
  # watching: the review page, the coach thread (when the receipt came in
  # through the coach) and the household's "to check" strip on the table.
  class ReadJob < ApplicationJob
    queue_as :default
    discard_on ActiveRecord::RecordNotFound

    def perform(scan_id)
      scan = ReceiptScan.find(scan_id)
      return unless scan.reading?

      Receipts::Reader.call(scan)
      Receipts::Notifier.new(scan.reload).read_finished
    end
  end
end
