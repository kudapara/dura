module Receipts
  # v1.1, behind config.x.receipt_reading (PRD §8.5). Suggests only: the result
  # is stored on the entry and shown for the user to confirm. Never edits money.
  class ExtractJob < ApplicationJob
    queue_as :default
    discard_on ActiveRecord::RecordNotFound

    SCHEMA = {
      type: "object",
      properties: {
        total: { type: "number" }, merchant: { type: "string" }, date: { type: "string" },
        line_items: { type: "array", items: { type: "object", properties: { name: { type: "string" }, amount: { type: "number" } } } }
      },
      required: %w[total merchant date line_items]
    }.freeze

    def perform(entry_id)
      return unless Rails.configuration.x.receipt_reading && Coach.configured?
      entry = Entry.find(entry_id)
      # Reads the first photo or PDF of the spend's receipts.
      blob = entry.receipts_attachments.includes(:blob).order(:id).first&.blob
      return unless blob
      # The receipt on a spend someone recorded: their own AI consent (K-5).
      return unless AiGate.allowed?(household: entry.household, user: entry.created_by)

      blob.open do |file|
        # A HEIC page is converted to JPEG for the model; the temp file must
        # stay referenced until the request is done (a Tempfile is unlinked
        # when it is garbage collected).
        jpeg = Receipts::Media.jpeg_for_reading(file.path) if Receipts::Media.heif?(blob.content_type)
        begin
          response = AiGate.chat(household: entry.household, user: entry.created_by,
            model: Rails.configuration.x.coach.model, provider: Rails.configuration.x.coach.provider.to_sym, assume_model_exists: true)
            .with_schema(SCHEMA)
            .ask("Read this receipt. Return the total, merchant, date (YYYY-MM-DD) and line items.", with: jpeg ? jpeg.path : file.path)
          Coach.log_usage(entry.household, tokens: Coach.tokens_used(response), kind: "receipt")
          data = response.content.is_a?(Hash) ? response.content : JSON.parse(response.content.to_s)
          entry.update_columns(receipt_extraction: data.slice("total", "merchant", "date", "line_items"))
        ensure
          jpeg&.close!
        end
      end
    rescue RubyLLM::Error, JSON::ParserError, Faraday::Error, Vips::Error => e
      Rails.logger.warn({ event: "receipt.extract_error", entry_id: entry_id, error: e.class.name }.to_json)
    end
  end
end
