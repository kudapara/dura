require "test_helper"

class CoachConfigurationTest < ActiveSupport::TestCase
  def with_provider(provider, key_attr = nil, key = nil)
    coach = Rails.configuration.x.coach
    original_provider = coach.provider
    original_key = RubyLLM.config.public_send(key_attr) if key_attr
    coach.provider = provider
    RubyLLM.config.public_send(:"#{key_attr}=", key) if key_attr
    yield
  ensure
    coach.provider = original_provider
    RubyLLM.config.public_send(:"#{key_attr}=", original_key) if key_attr
  end

  test "openrouter is configured once its key is present" do
    with_provider("openrouter", :openrouter_api_key, nil) { assert_not Coach.configured? }
    with_provider("openrouter", :openrouter_api_key, "or-test") { assert Coach.configured? }
  end

  test "any RubyLLM provider works by its <provider>_api_key" do
    with_provider("deepseek", :deepseek_api_key, "ds-test") { assert Coach.configured? }
    with_provider("anthropic", :anthropic_api_key, "") { assert_not Coach.configured? }
  end

  test "an unknown provider is never configured" do
    with_provider("nonsense") { assert_not Coach.configured? }
  end

  test "defaults to OpenRouter with deepseek v4.1 flash" do
    skip "overridden by env/credentials" if ENV["COACH_PROVIDER"] || ENV["COACH_MODEL"] || Rails.application.credentials.ai
    assert_equal "openrouter", Rails.configuration.x.coach.provider
    assert_equal "deepseek/deepseek-v4.1-flash", Rails.configuration.x.coach.model
  end

  # RubyLLM 2 moved token counts to Message#tokens; the old
  # input_tokens/output_tokens readers are gone.
  test "tokens_used reads a RubyLLM reply's token counts" do
    reply = RubyLLM::Message.new(role: :assistant, content: "Fine", input_tokens: 120, output_tokens: 30)
    assert_equal 150, Coach.tokens_used(reply)
    assert_equal 0, Coach.tokens_used(RubyLLM::Message.new(role: :assistant, content: "No usage"))
  end

  test "coach tools declare their arguments for the model" do
    household = Households::Setup.call(user: User.create!(first_name: "T", email_address: "t-#{SecureRandom.hex(3)}@example.test", password: "password123"),
      name: "T", envelope_names: [ "Groceries" ], goal_name: "Fund", goal_cents: 1_000)
    schemas = Coach::Tools.for(household).to_h { |t| [ t.name, t.parameters_schema ] }
    assert_equal %w[affordability bills_due entries item_purchases month_recap my_notifications my_reminders piggy_projection plan savings_goals spending_by_envelope what_we_buy], schemas.keys.sort
    assert_equal [], schemas["savings_goals"]["required"], "savings_goals takes no arguments"
    assert_equal [], schemas["my_reminders"]["required"], "my_reminders takes no arguments"
    assert_equal [], schemas["bills_due"]["required"], "bills_due's month is optional"
    assert_equal [ "envelope" ], schemas["entries"]["required"]
    assert_equal %w[amount envelope], schemas["affordability"]["required"].sort
    assert_equal "number", schemas.dig("affordability", "properties", "amount", "type")
    assert_equal [], schemas["plan"]["required"], "plan's amount is optional"
  end
end
