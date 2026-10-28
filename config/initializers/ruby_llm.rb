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

Rails.application.config.x.coach.provider = (ai[:provider] || ENV.fetch("COACH_PROVIDER", "openrouter")).to_s
Rails.application.config.x.coach.model = RubyLLM.config.default_model
