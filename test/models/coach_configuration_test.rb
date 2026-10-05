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
end
