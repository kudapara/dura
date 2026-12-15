module Receipts
  # Adds or removes receipt files on a recorded spend. Files are evidence, not
  # money: no posting changes, so the entry stays as recorded. Allowed while
  # the spend could still be edited (Entry#receipts_editable?), by any member
  # of its household, the same rule as the pencil.
  class EntryFiles
    def initialize(household:, user:, entry_id:)
      @household = household
      @user = user
      @entry = household.entries.find(entry_id)
    end

    attr_reader :entry

    def add(inputs)
      editable!
      inputs = Array(inputs).compact_blank
      raise Ledger::Error, "Pick a photo or a PDF of the receipt." if inputs.empty?
      room = Receipts::Media::MAX_PAGES - @entry.receipts.size
      raise Ledger::Error, "A spend can have up to #{Receipts::Media::MAX_PAGES} receipt files." if inputs.size > room
      @entry.receipts.attach(Receipts::Media.attachables(inputs))
      log("receipt.added", count: inputs.size)
      @entry
    rescue Receipts::Media::Invalid => e
      raise Ledger::Error, e.message
    end

    # The file is purged only when nothing else holds it: a revised spend
    # shares its receipts with the undone original (Active Storage refuses to
    # purge a blob that is still attached).
    def remove(attachment_id)
      editable!
      @entry.receipts_attachments.find(attachment_id).purge_later
      log("receipt.removed", count: 1)
      @entry
    end

    private
      def editable!
        raise Ledger::Error, "Receipts on this entry can't be changed any more." unless @entry.receipts_editable?
      end

      def log(event, count:)
        Rails.logger.info({ event: event, household_id: @household.id, entry_id: @entry.id, user_id: @user.id, count: count }.to_json)
      end
  end
end
