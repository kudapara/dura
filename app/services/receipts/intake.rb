module Receipts
  # Turns uploaded files into receipt scans, for the app, the coach and the
  # API. Every file passes Receipts::Media first (type sniffed from the
  # bytes, size, HEIC check).
  #
  # mode "pages": all files are pages of one receipt (a long slip photographed
  # in parts, front and back), read together as one scan.
  # mode "separate": one scan per file.
  #
  # The daily cap counts scans, so a multi-page receipt counts once.
  class Intake
    MODES = %w[pages separate].freeze

    class LimitReached < StandardError; end

    def self.call(...) = new(...).call

    def initialize(household:, user:, files:, source: "camera", mode: nil)
      @household = household
      @user = user
      @files = Array(files).compact_blank
      @source = source
      @mode = MODES.include?(mode.to_s) ? mode.to_s : "pages"
    end

    # Returns the new scans (each already queued for reading). Raises
    # Receipts::Media::Invalid or LimitReached with a message for a person.
    def call
      raise Receipts::Media::Invalid, "Pick a photo or a PDF of the receipt." if @files.empty?
      groups = @mode == "separate" ? @files.map { |f| [ f ] } : [ @files ]
      if groups.size > Receipts::Media::MAX_PAGES * 3
        raise Receipts::Media::Invalid, "Upload up to #{Receipts::Media::MAX_PAGES * 3} receipts at a time."
      end
      raise LimitReached, ReceiptScan.limit_message(@household, adding: groups.size) if ReceiptScan.limit_reached?(@household, adding: groups.size)

      attachables = groups.map { |group| Receipts::Media.attachables(group) }
      scans = ReceiptScan.transaction do
        attachables.map do |pages|
          scan = @household.receipt_scans.new(user: @user, source: @source)
          scan.pages.attach(pages)
          scan.save!
          scan
        end
      end
      scans.each do |scan|
        Receipts::ReadJob.perform_later(scan.id)
        Rails.logger.info({ event: "receipt.scan_created", household_id: @household.id, scan_id: scan.id, pages: scan.page_count, source: @source }.to_json)
      end
      Receipts::Notifier.new(scans.last).inbox
      scans
    rescue ActiveRecord::RecordInvalid => e
      raise Receipts::Media::Invalid, e.record.errors.full_messages.to_sentence
    end
  end
end
