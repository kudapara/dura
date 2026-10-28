# OpenRouter data policy (Terms/Privacy gate E-4, same as Muchiround's
# MuchiAi::OpenRouterPrivacy, Legal E7).
#
# Every request body Dura POSTs to OpenRouter carries
#   provider: { data_collection: "deny" }
# so OpenRouter only routes to upstream providers that do not store or train on
# the data (coach chats, weekly insights, receipt images and emails). Other
# provider preferences are kept; data_collection is always forced to "deny".
#
# config/initializers/ruby_llm.rb applies this to every RubyLLM HTTP POST, so
# no call site can forget it. If no compliant upstream serves the model,
# OpenRouter answers 404 "No endpoints found matching your data policy"; that
# surfaces as a RubyLLM::Error the call sites already rescue. Never retry
# without the setting.
#
# If the provider is ever switched away from OpenRouter, Legal must review the
# Privacy Notice again first (E-4).
module OpenRouterPrivacy
  DATA_COLLECTION = "deny".freeze
  DEFAULT_HOST = "openrouter.ai".freeze

  module_function

  # A copy of +body+ with provider.data_collection = "deny". Keeps the key
  # style (String or Symbol) so the payload never carries both :provider and
  # "provider".
  def apply(body)
    return body unless body.is_a?(Hash)

    string_keys = body.key?("provider") || (!body.key?(:provider) && body.keys.first.is_a?(String))
    existing = body["provider"] || body[:provider]
    existing = existing.respond_to?(:to_h) ? existing.to_h : {}

    merged = existing.reject { |k, _| k.to_s == "data_collection" }
    merged[string_keys ? "data_collection" : :data_collection] = DATA_COLLECTION

    out = body.reject { |k, _| k.to_s == "provider" }
    out[string_keys ? "provider" : :provider] = merged
    out
  end

  # True when +url+ points at OpenRouter (or the configured OpenRouter base).
  def openrouter_url?(url)
    host = URI.parse(url.to_s).host.to_s.downcase
    return false if host.blank?

    configured = URI.parse(RubyLLM.config.openrouter_api_base.presence || "https://#{DEFAULT_HOST}/api/v1").host.to_s.downcase
    host == configured || host == DEFAULT_HOST || host.end_with?(".#{DEFAULT_HOST}")
  rescue URI::InvalidURIError
    false
  end
end
