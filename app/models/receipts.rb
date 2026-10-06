# Receipt scanning settings. Reading uses RubyLLM like the coach, but needs a
# vision model, so it has its own model setting:
#
#   RECEIPT_MODEL=google/gemini-3.5-flash   (default)
#   RECEIPT_PROVIDER=openrouter             (default: the coach provider)
module Receipts
  DEFAULT_MODEL = "google/gemini-3.5-flash".freeze

  def self.model = ENV["RECEIPT_MODEL"].presence || DEFAULT_MODEL
  def self.provider = (ENV["RECEIPT_PROVIDER"].presence || Rails.configuration.x.coach.provider).to_sym

  def self.configured?
    key = :"#{provider}_api_key"
    RubyLLM.config.respond_to?(key) && RubyLLM.config.public_send(key).present?
  end
end
