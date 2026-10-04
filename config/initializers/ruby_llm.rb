# AI coach provider/model are configurable via credentials (PRD §3, §8):
#
#   ai:
#     provider: anthropic          # or xai, openai, gemini, ...
#     model: claude-sonnet-4-6
#     anthropic_api_key: ...
#
# ENV fallbacks: COACH_PROVIDER, COACH_MODEL, ANTHROPIC_API_KEY, XAI_API_KEY, OPENAI_API_KEY.
ai = Rails.application.credentials.ai || {}

RubyLLM.configure do |config|
  config.anthropic_api_key = ai[:anthropic_api_key] || ENV["ANTHROPIC_API_KEY"]
  config.xai_api_key = ai[:xai_api_key] || ENV["XAI_API_KEY"]
  config.openai_api_key = ai[:openai_api_key] || ENV["OPENAI_API_KEY"]
  config.gemini_api_key = ai[:gemini_api_key] || ENV["GEMINI_API_KEY"]
  config.default_model = ai[:model] || ENV.fetch("COACH_MODEL", "claude-sonnet-4-6")
  config.logger = Rails.logger
  config.request_timeout = 60
  config.max_retries = 2
end

Rails.application.config.x.coach.provider = (ai[:provider] || ENV.fetch("COACH_PROVIDER", "anthropic")).to_s
Rails.application.config.x.coach.model = RubyLLM.config.default_model
