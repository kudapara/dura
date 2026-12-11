module Coach
  QUICK_PROMPTS = [
    "How are we doing this month?",
    "Where is our money leaking?",
    "Can we afford a $40 treat this weekend?",
    "How fast will the piggy reach its goal?"
  ].freeze

  UNCONFIGURED_MESSAGE = "The coach isn't switched on yet. Everything else on the table works without it.".freeze
  ERROR_MESSAGE = "The coach couldn't answer just now. Try again in a moment.".freeze

  def self.configured?
    key = :"#{Rails.configuration.x.coach.provider}_api_key"
    RubyLLM.config.respond_to?(key) && RubyLLM.config.public_send(key).present?
  end

  def self.system_prompt
    @system_prompt ||= Rails.root.join("app/prompts/coach_system.md").read
  end

  # user: the person asking (the coach chat), or nil for household background
  # work (the weekly check-in). AiGate decides whether it may run at all (K-5)
  # and raises AiGate::Off if not. In background work only the members whose
  # consent switched AI on are named, with their notes (Legal 5.6 Q-7).
  def self.chat(household, user:)
    visible = (user || household.pocket?) ? nil : AiGate.consenting_members(household).ids
    AiGate.chat(household: household, user: user,
        model: Rails.configuration.x.coach.model, provider: Rails.configuration.x.coach.provider.to_sym, assume_model_exists: true)
      .with_instructions(system_prompt)
      .with_instructions("Household data (JSON):\n#{Context.new(household, visible_user_ids: visible).to_json}", append: true)
      .with_tools(*Tools.for(household, visible_user_ids: visible, user: user))
      .with_temperature(0.3)
  end

  # Input + output tokens for one model reply (RubyLLM 2: Message#tokens).
  def self.tokens_used(message)
    tokens = message.respond_to?(:tokens) ? message.tokens : nil
    tokens ? tokens.input.to_i + tokens.output.to_i : 0
  end

  def self.log_usage(household, tokens:, kind:)
    Rails.logger.info({ event: "coach.tokens", household_id: household.id, kind: kind, tokens: tokens }.to_json)
  end
end
