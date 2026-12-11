require "test_helper"

# Security F-1: notes, amounts and coach questions must never reach the log.
# Every line Rails writes to log/test.log is captured while real web and API
# requests run, at the test log level (debug, so SQL binds and job arguments
# are covered too; production runs at info).
class LogFilteringTest < ActionDispatch::IntegrationTest
  FRAME = { "Turbo-Frame" => "sheet" }.freeze
  TURBO = { "Accept" => "text/vnd.turbo-stream.html" }.freeze

  # Distinctive values, so a hit can only come from these requests.
  CASH_IN = "8642.18"
  SPEND = "4321.09"
  INCOME = "2468.13"
  SECRETS = [
    "qx-cashin-note", "qx-spend-note", "qx-coach-question", "qx-api-note", "qx-move-note", "qx-income-note",
    "2468.13", "246813", "2,468.13",
    "8642.18", "864218", "8,642.18", "4321.09", "432109", "4,321.09", %("1357"), "135700", "1,357.00"
  ].freeze

  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
    @token = Session.issue_token!(user: @user, name: "Log test").token
    sign_in_as @user
    Rails.cache.clear
  end

  test "notes, amounts and coach content stay out of the log" do
    log = capture_log do
      post cash_ins_path, headers: FRAME, params: { cash_in: { funding_source_id: @household.funding_sources.first.id,
        electronic: CASH_IN, cash: CASH_IN, note: "qx-cashin-note", splits: { @groceries.id => CASH_IN } } }
      assert_response :success

      post envelope_spends_path(@groceries), headers: FRAME,
        params: { spend: { amount: SPEND, note: "qx-spend-note", cash_envelope_id: @groceries.id } }
      assert_response :success

      post envelope_moves_path(@groceries), headers: FRAME,
        params: { move: { to_id: @transport.id, amount: "1357", note: "qx-move-note" } }
      assert_response :success

      perform_enqueued_jobs do
        with_coach_configured(false) do
          post coach_messages_path, headers: TURBO, params: { message: { content: "qx-coach-question" } }
        end
      end
      assert_response :success

      post "/api/v1/households/#{@household.id}/spends", as: :json,
        headers: { "Authorization" => "Bearer #{@token}", "Idempotency-Key" => "log-test-1" },
        params: { envelope_id: @transport.id, amount: "1357", note: "qx-api-note" }
      assert_response :created

      post envelope_cash_counts_path(@groceries), headers: FRAME,
        params: { cash_count: { counted: SPEND, reason: "lost" } }
      assert_response :success

      post expected_incomes_path, headers: FRAME,
        params: { expected_income: { name: "Salary", amount: INCOME, funding_source_id: @household.funding_sources.first.id,
          expected_on: "2026-12-25", repeat: "monthly", note: "qx-income-note" } }
      assert_response :see_other

      get payday_plan_path(cash: INCOME)
      assert_response :success
    end

    assert_equal 4321_09, @groceries.reload.balance_cents, "the requests really ran"
    assert_includes log, "[FILTERED]"
    assert_includes log, %("event":"ledger.spend"), "ledger lines are still written"
    leaks = SECRETS.select { |s| log.include?(s) }
    assert_empty leaks, "found in the log: #{leaks.inspect}\n#{leaks.flat_map { |s| log.lines.grep(/#{Regexp.escape(s)}/) }.first(5).join}"
  end

  test "the filter masks money and free text but keeps ids readable" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    params = {
      "entry" => { "note" => "x", "amount" => "5" }, "message" => { "content" => "z" }, "password" => "p",
      "cash_in" => { "funding_source_id" => "3", "electronic" => "10", "cash" => "9", "note" => "n", "splits" => { "4" => "9" },
        "repayments" => { "7" => "40" } },
      "loan" => { "kind" => "joint", "amount" => "2000", "rate" => "10", "purpose" => "Phone", "destination_envelope_id" => "4" },
      "spend" => { "amount" => "5", "note" => "n", "cash_envelope_id" => "4", "receipt_signed_id" => "s" },
      "cash_count" => { "counted" => "5", "reason" => "lost" },
      "receipt" => { "lines" => [ { "name" => "Bread", "amount" => "1" } ], "paid_with" => "4" },
      "envelope" => { "name" => "Rent", "monthly_budget" => "300" }, "piggy" => { "goal" => "9", "goal_name" => "Trip" },
      "expected_income" => { "amount" => "5", "note" => "n" }, "cash" => "7",
      "amount_cents" => 500, "goal_cents" => 900, "merchant" => "OK Mart", "envelope_id" => "4", "kind" => "spend"
    }
    f = filter.filter(params)

    assert_equal "[FILTERED]", f.dig("entry", "note")
    assert_equal "[FILTERED]", f.dig("entry", "amount")
    assert_equal "[FILTERED]", f["message"]
    %w[electronic cash note splits repayments].each { |k| assert_equal "[FILTERED]", f.dig("cash_in", k), k }
    %w[amount rate purpose].each { |k| assert_equal "[FILTERED]", f.dig("loan", k), k }
    assert_equal "4", f.dig("loan", "destination_envelope_id")
    %w[amount note].each { |k| assert_equal "[FILTERED]", f.dig("spend", k), k }
    %w[counted reason].each { |k| assert_equal "[FILTERED]", f.dig("cash_count", k), k }
    assert_equal "[FILTERED]", f.dig("receipt", "lines")
    assert_equal "[FILTERED]", f.dig("envelope", "monthly_budget")
    assert_equal "[FILTERED]", f.dig("piggy", "goal")
    assert_equal "[FILTERED]", f.dig("piggy", "goal_name")
    %w[amount_cents goal_cents merchant cash].each { |k| assert_equal "[FILTERED]", f[k], k }
    %w[amount note].each { |k| assert_equal "[FILTERED]", f.dig("expected_income", k), k }

    assert_equal "3", f.dig("cash_in", "funding_source_id")
    assert_equal "4", f.dig("spend", "cash_envelope_id")
    assert_equal "4", f.dig("receipt", "paid_with")
    assert_equal "Rent", f.dig("envelope", "name")
    assert_equal "4", f["envelope_id"]
    assert_equal "spend", f["kind"]
  end

  test "Action Cable and RubyLLM never log payloads, even at debug" do
    [ ActionCable.server.logger, RubyLLM.logger ].each do |logger|
      assert_kind_of InfoFloorLogger, logger
      assert_not logger.debug?
    end
    log = capture_log do
      ActionCable.server.broadcast("log-test", { html: "qx-broadcast" })
      RubyLLM.logger.debug("qx-llm-body")
      RubyLLM.logger.info("qx-llm-info")
    end
    assert_not_includes log, "qx-broadcast"
    assert_not_includes log, "qx-llm-body"
    assert_includes log, "qx-llm-info"
  end

  private
    def capture_log
      io = StringIO.new
      sink = ActiveSupport::Logger.new(io, level: Rails.logger.level)
      Rails.logger.broadcast_to(sink)
      yield
      io.string
    ensure
      Rails.logger.stop_broadcasting_to(sink) if sink
    end
end
