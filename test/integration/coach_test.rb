require "test_helper"

class CoachTest < ActionDispatch::IntegrationTest
  TURBO = { "Accept" => "text/vnd.turbo-stream.html" }.freeze

  setup do
    @household = create_household
    @user = give_ai_consent!(owner_of(@household))
    cash_in!(@household, { env(@household, "Groceries") => 5_000 })
    sign_in_as @user
    Rails.cache.clear
  end

  test "without an API key the coach says so and the app keeps working" do
    with_coach_configured(false) do
      post coach_messages_path, headers: TURBO, params: { message: { content: "How are we doing?" } }
    end
    assert_response :success
    assert_includes CGI.unescapeHTML(response.body), Coach::UNCONFIGURED_MESSAGE
    assert_equal %w[user assistant], CoachMessage.order(:id).pluck(:role)
  end

  test "with a key the reply is queued, not answered inline" do
    with_coach_configured(true) do
      assert_enqueued_with(job: Coach::ReplyJob) do
        post coach_messages_path, headers: TURBO, params: { message: { content: "Where is money leaking?" } }
      end
    end
    assert_equal "pending", CoachMessage.find_by!(role: "assistant").status
  end

  test "blank questions are rejected" do
    post coach_messages_path, headers: TURBO, params: { message: { content: "   " } }
    assert_response :unprocessable_entity
  end

  test "the daily limit is enforced per user per household" do
    limit = Rails.configuration.x.coach.daily_message_limit
    with_coach_configured(false) do
      limit.times { post coach_messages_path, headers: TURBO, params: { message: { content: "Hi" } } }
      post coach_messages_path, headers: TURBO, params: { message: { content: "One more" } }
    end
    assert_response :too_many_requests
    assert_includes response.body, "questions today"
  end

  test "history is trimmed to the configured size" do
    keep = Rails.configuration.x.coach.history_size * 2
    with_coach_configured(false) do
      (keep / 2 + 3).times { post coach_messages_path, headers: TURBO, params: { message: { content: "Hi" } } }
    end
    assert_equal keep, CoachMessage.where(user: @user, household: @household).count
  end
end

class CoachDataScopeTest < ActiveSupport::TestCase
  setup do
    @household = create_household(name: "Mine")
    @other = create_household(name: "Theirs")
    cash_in!(@household, { env(@household, "Groceries") => 5_000 })
    cash_in!(@other, { env(@other, "Groceries") => 99_900 })
    @other.envelopes.create!(name: "Secret stash", emoji: "🔒", color: Envelope::COLORS.first)
  end

  test "context only contains this household, without emails" do
    json = Coach::Context.new(@household).to_json
    assert_includes json, "Mine"
    assert_not_includes json, "Theirs"
    assert_not_includes json, "Secret stash"
    assert_not_includes json, "999"
    assert_not_includes json, "@example.test"
  end

  test "tools can't look up another household's envelopes" do
    tools = Coach::Tools.for(@household)
    entries_tool = tools.find { it.name == "entries" }
    result = entries_tool.execute(envelope: "Secret stash")
    assert result[:error]

    spending = tools.find { it.name == "spending_by_envelope" }.execute
    assert_equal LedgerTestHelper::PRESETS.sort, spending[:envelopes].map { it[:name] }.sort
  end

  test "the reply job falls back gracefully when unconfigured" do
    user = owner_of(@household)
    CoachMessage.create!(household: @household, user: user, role: "user", content: "Hi")
    reply = CoachMessage.create!(household: @household, user: user, role: "assistant", status: "pending")
    with_coach_configured(false) { Coach::ReplyJob.perform_now(reply.id) }
    assert_equal "unconfigured", reply.reload.status
  end
end
