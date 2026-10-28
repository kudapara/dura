require "test_helper"

# Terms/Privacy gate E-4: every Dura RubyLLM call to OpenRouter carries
# provider.data_collection = "deny". The HTTP layer is replaced by a Faraday
# adapter that records each outgoing request body, so these tests run the real
# call sites and RubyLLM payload building end to end, offline.
class OpenRouterPrivacyTest < ActiveSupport::TestCase
  # Stands in for the network: records each request and answers with a canned
  # OpenRouter chat completion (or an SSE stream when RubyLLM streams).
  class CaptureAdapter < Faraday::Adapter
    class << self
      attr_accessor :requests, :reply
    end
    self.requests = []
    self.reply = "ok"

    def call(env)
      super
      self.class.requests << { url: env.url.to_s, body: JSON.parse(env.request_body.to_s) }
      if (on_data = env.request.on_data)
        sse = [
          "data: #{{ choices: [ { delta: { role: "assistant", content: self.class.reply } } ] }.to_json}\n\n",
          "data: #{{ choices: [ { delta: {} } ], usage: { prompt_tokens: 3, completion_tokens: 2 } }.to_json}\n\n",
          "data: [DONE]\n\n"
        ].join
        on_data.call(sse, sse.bytesize, env)
        save_response(env, 200, +"", { "Content-Type" => "text/event-stream" })
      else
        body = { choices: [ { message: { role: "assistant", content: self.class.reply } } ],
                 usage: { prompt_tokens: 3, completion_tokens: 2 } }.to_json
        save_response(env, 200, body, { "Content-Type" => "application/json" })
      end
      @app.call(env)
    end
  end

  setup do
    @config = RubyLLM.config
    @saved = [ @config.faraday_adapter, @config.openrouter_api_key, @config.max_retries ]
    @config.faraday_adapter = CaptureAdapter
    @config.openrouter_api_key = "test-key"
    @config.max_retries = 0
    CaptureAdapter.requests = []
    CaptureAdapter.reply = "ok"

    @household = create_household
    # AI consent on (K-5), so every call site actually reaches the transport.
    @user = give_ai_consent!(owner_of(@household))
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 10_000 })
  end

  teardown do
    @config.faraday_adapter, @config.openrouter_api_key, @config.max_retries = @saved
  end

  def assert_every_request_denies_data_collection(count: 1)
    requests = CaptureAdapter.requests
    assert_equal count, requests.size, "expected #{count} OpenRouter request(s), got #{requests.map { it[:url] }}"
    requests.each do |req|
      assert_match %r{\Ahttps://openrouter\.ai/api/v1/}, req[:url]
      assert_equal "deny", req[:body].dig("provider", "data_collection"), "request body: #{req[:body].keys}"
    end
  end

  def receipt_png
    { io: file_fixture("receipt.png").open, filename: "receipt.png", content_type: "image/png" }
  end

  test "the patch wraps the gem's Connection#post and forwards its keywords" do
    post = RubyLLM::Transport::Connection.instance_method(:post)
    assert_equal RubyLLMOpenRouterDataPolicy, post.owner
    assert_equal RubyLLM::Transport::Connection, post.super_method.owner
    gem_kwargs = post.super_method.parameters.select { |kind, _| %i[key keyreq].include?(kind) }.map(&:last)
    assert_includes gem_kwargs, :stream
    assert_includes RubyLLMOpenRouterDataPolicy.instance_method(:post).parameters, [ :keyrest, :options ]
  end

  test "production providers are OpenRouter" do
    assert_equal "openrouter", Rails.configuration.x.coach.provider
    assert_equal :openrouter, Receipts.provider
  end

  test "coach chat (streamed reply) carries data_collection deny" do
    CoachMessage.create!(household: @household, user: @user, role: "user", content: "How are we doing?")
    reply = CoachMessage.create!(household: @household, user: @user, role: "assistant", status: "pending")

    Coach::ReplyJob.perform_now(reply.id)

    assert_every_request_denies_data_collection
    assert CaptureAdapter.requests.first[:body]["stream"], "the coach streams"
    assert_equal [ "done", "ok" ], reply.reload.values_at(:status, :content)
  end

  test "weekly insight carries data_collection deny" do
    CaptureAdapter.reply = "Groceries are on track."

    Coach::WeeklyInsightJob.perform_now(@household.id)

    assert_every_request_denies_data_collection
    assert_equal "Groceries are on track.", @household.insights.last.content
  end

  test "receipt reader (image) carries data_collection deny" do
    CaptureAdapter.reply = { is_receipt: false, items: [] }.to_json
    scan = @household.receipt_scans.create!(user: @user, source: "camera", status: "reading", image: receipt_png)

    Receipts::Reader.call(scan)

    assert_every_request_denies_data_collection
    assert_equal "google/gemini-3.5-flash", CaptureAdapter.requests.first[:body]["model"]
    assert_equal "failed", scan.reload.status, "the canned reply says it isn't a receipt"
  end

  test "receipt reader (email text) carries data_collection deny" do
    CaptureAdapter.reply = { is_receipt: false, items: [] }.to_json
    scan = @household.receipt_scans.create!(user: @user, source: "email", status: "reading", email_text: "OK Mart: bread 1.20")

    Receipts::Reader.call(scan)

    assert_every_request_denies_data_collection
  end

  test "receipt extract job carries data_collection deny" do
    CaptureAdapter.reply = { total: 1.2, merchant: "OK Mart", date: "2026-10-01", line_items: [] }.to_json
    entry = spend!(@household, @groceries, 120)
    entry.receipt.attach(receipt_png)
    saved, Rails.configuration.x.receipt_reading = Rails.configuration.x.receipt_reading, true

    Receipts::ExtractJob.perform_now(entry.id)

    assert_every_request_denies_data_collection
    assert_equal "OK Mart", entry.reload.receipt_extraction["merchant"]
  ensure
    Rails.configuration.x.receipt_reading = saved
  end

  test "apply keeps other provider preferences and overrides an opt-in" do
    body = { model: "m", provider: { order: [ "a" ], data_collection: "allow" } }
    assert_equal({ model: "m", provider: { order: [ "a" ], data_collection: "deny" } }, OpenRouterPrivacy.apply(body))
    assert_equal({ "model" => "m", "provider" => { "data_collection" => "deny" } }, OpenRouterPrivacy.apply({ "model" => "m" }))
  end

  test "only OpenRouter hosts get the policy" do
    assert OpenRouterPrivacy.openrouter_url?("https://openrouter.ai/api/v1/chat/completions")
    assert_not OpenRouterPrivacy.openrouter_url?("https://api.anthropic.com/v1/messages")
    assert_not OpenRouterPrivacy.openrouter_url?("chat/completions")
  end
end
