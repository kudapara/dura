# OpenRouter data policy (Terms/Privacy gate E-4, same as Muchiround's
# MuchiAi::OpenRouterPrivacy, Legal E7) and the host allowlist for the
# CDPA s28/29 transfer letter.
#
# Every request body Dura POSTs to OpenRouter carries
#   provider: { only: [...], order: [...], allow_fallbacks: false,
#               data_collection: "deny" }
# - data_collection "deny": OpenRouter only routes to upstreams that do not
#   store or train on the data (coach chats, weekly insights, receipt images
#   and emails).
# - only/order/allow_fallbacks: the request may only be served by the US/EU
#   hosts pinned for that model in PROVIDERS. "deny" on its own does NOT keep
#   data out of other countries: on 29 Oct 2026 Baidu (CN) and SiliconFlow (SG)
#   both served deepseek-v4.1-flash with data_collection "deny".
#
# Any provider preference a caller sets for these four keys is overridden.
# A model with no PROVIDERS entry is refused before anything is sent
# (UnpinnedModel, a RubyLLM::Error the call sites already rescue), so an env
# override such as COACH_MODEL=some/other-model fails closed instead of going
# to an unvetted host. To add a model: pick hosts from
# GET https://openrouter.ai/api/v1/models/<id>/endpoints, check each one's
# country (GET /api/v1/providers) and that it answers with
# data_collection "deny", then update docs/ai-providers.md (Legal cites it).
#
# If no pinned host is up, OpenRouter answers an error; that surfaces as a
# RubyLLM::Error. Never retry without these settings.
#
# config/initializers/ruby_llm.rb applies this to every RubyLLM HTTP POST, so
# no call site can forget it. If the provider is ever switched away from
# OpenRouter, Legal must review the Privacy Notice again first (E-4).
module OpenRouterPrivacy
  DATA_COLLECTION = "deny".freeze
  DEFAULT_HOST = "openrouter.ai".freeze

  # Model id => OpenRouter provider slugs / endpoint tags, in routing order.
  # Countries and evidence: docs/ai-providers.md.
  PROVIDERS = {
    # Coach chat, weekly insight, receipt extract job (COACH_MODEL).
    "deepseek/deepseek-v4.1-flash" => %w[fireworks/us coreweave inference-net/us gmicloud].freeze,
    # Receipt reader, image and email text (RECEIPT_MODEL).
    "google/gemini-3.5-flash" => %w[google-vertex/us].freeze
  }.freeze

  POLICY_KEYS = %w[only order allow_fallbacks data_collection].freeze

  # Raised for a request whose model has no pinned hosts. Nothing is sent.
  class UnpinnedModel < RubyLLM::Error; end

  module_function

  # The provider hosts pinned for +model+, or nil.
  def providers_for(model)
    PROVIDERS[model.to_s]
  end

  # A copy of +body+ with provider.only and provider.order = the model's
  # pinned hosts, allow_fallbacks = false and data_collection = "deny". Keeps
  # the key style (String or Symbol) so the payload never carries both
  # :provider and "provider". Raises UnpinnedModel when the model isn't in
  # PROVIDERS.
  def apply(body)
    return body unless body.is_a?(Hash)

    model = body["model"] || body[:model]
    hosts = providers_for(model)
    raise UnpinnedModel, "OpenRouter model #{model.inspect} has no pinned US/EU providers (OpenRouterPrivacy::PROVIDERS)" unless hosts

    string_keys = body.key?("provider") || (!body.key?(:provider) && body.keys.first.is_a?(String))
    key = ->(name) { string_keys ? name : name.to_sym }
    existing = body["provider"] || body[:provider]
    existing = existing.respond_to?(:to_h) ? existing.to_h : {}

    merged = existing.reject { |k, _| POLICY_KEYS.include?(k.to_s) }
    merged[key.("only")] = hosts.dup
    merged[key.("order")] = hosts.dup
    merged[key.("allow_fallbacks")] = false
    merged[key.("data_collection")] = DATA_COLLECTION

    out = body.reject { |k, _| k.to_s == "provider" }
    out[key.("provider")] = merged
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
