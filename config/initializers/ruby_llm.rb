# AI coach provider/model (PRD §3, §8). Production runs through OpenRouter:
#
#   COACH_PROVIDER=openrouter  COACH_MODEL=deepseek/deepseek-v4.1-flash
#   OPENROUTER_API_KEY=...
#
# Any RubyLLM provider works; set COACH_PROVIDER and that provider's key, via
# ENV or credentials (ai: provider/model/<provider>_api_key).
ai = Rails.application.credentials.ai || {}

RubyLLM.configure do |config|
  config.openrouter_api_key = ai[:openrouter_api_key] || ENV["OPENROUTER_API_KEY"]
  config.anthropic_api_key = ai[:anthropic_api_key] || ENV["ANTHROPIC_API_KEY"]
  config.xai_api_key = ai[:xai_api_key] || ENV["XAI_API_KEY"]
  config.openai_api_key = ai[:openai_api_key] || ENV["OPENAI_API_KEY"]
  config.gemini_api_key = ai[:gemini_api_key] || ENV["GEMINI_API_KEY"]
  config.deepseek_api_key = ai[:deepseek_api_key] || ENV["DEEPSEEK_API_KEY"]
  config.default_model = ai[:model] || ENV.fetch("COACH_MODEL", "deepseek/deepseek-v4.1-flash")
  # Never debug: RubyLLM logs prompts and replies at debug (log_privacy.rb).
  config.logger = InfoFloorLogger.new(Rails.logger)
  config.request_timeout = 60
  config.max_retries = 2
end

# Data policy (Terms/Privacy gate E-4): every RubyLLM request to OpenRouter
# (coach chat, weekly insight, receipt reader, receipt extract job, and any
# future call) carries provider.data_collection = "deny" and is pinned to the
# model's US/EU hosts with no fallbacks (OpenRouterPrivacy::PROVIDERS,
# docs/ai-providers.md). An unpinned model is refused before it is sent.
#
# ruby_llm 2.x sends every provider HTTP POST (chat, streaming, embeddings,
# images, ...) through RubyLLM::Transport::Connection#post(url, payload, **).
# The constant is referenced directly so a gem upgrade that moves it fails at
# boot instead of silently dropping the policy;
# test/integration/open_router_privacy_test.rb pins the patch point.
#
# The patch module lives here (not under app/) so it isn't reloaded; it
# resolves OpenRouterPrivacy per call.
module RubyLLMOpenRouterDataPolicy
  def post(url, payload, **options, &)
    if payload.is_a?(Hash) && OpenRouterPrivacy.openrouter_url?(ruby_llm_request_target(url))
      payload = OpenRouterPrivacy.apply(payload)
    end
    super(url, payload, **options, &)
  end

  private
    # Where the request really goes: an absolute url wins, otherwise the base
    # this connection was built with.
    def ruby_llm_request_target(url)
      return url.to_s if url.to_s.match?(%r{\Ahttps?://}i)
      (@settings.respond_to?(:api_base) && @settings.api_base) || provider.api_base
    end
end
RubyLLM::Transport::Connection.prepend(RubyLLMOpenRouterDataPolicy) unless RubyLLM::Transport::Connection < RubyLLMOpenRouterDataPolicy

Rails.application.config.x.coach.provider = (ai[:provider] || ENV.fetch("COACH_PROVIDER", "openrouter")).to_s
Rails.application.config.x.coach.model = RubyLLM.config.default_model
