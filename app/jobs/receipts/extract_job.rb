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
      return unless entry.receipt.attached?

      entry.receipt.blob.open do |file|
        response = RubyLLM.chat(model: Rails.configuration.x.coach.model, provider: Rails.configuration.x.coach.provider.to_sym, assume_model_exists: true)
          .with_schema(SCHEMA)
          .ask("Read this receipt. Return the total, merchant, date (YYYY-MM-DD) and line items.", with: file.path)
        Coach.log_usage(entry.household, tokens: response.input_tokens.to_i + response.output_tokens.to_i, kind: "receipt")
        data = response.content.is_a?(Hash) ? response.content : JSON.parse(response.content.to_s)
        entry.update_columns(receipt_extraction: data.slice("total", "merchant", "date", "line_items"))
      end
    rescue RubyLLM::Error, JSON::ParserError, Faraday::Error => e
      Rails.logger.warn({ event: "receipt.extract_error", entry_id: entry_id, error: e.class.name }.to_json)
    end
  end
end
