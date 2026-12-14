require "test_helper"

# Savings goals end to end: the web form, the API, tenancy, the celebration
# firing once at the target, and undo of a contribution dropping progress.
class GoalsTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(name: "Moyo family", goal_cents: 40_000)
    @user = owner_of(@household)
    @school = env(@household, "Groceries")
    @piggy = @household.piggy
    @token = Session.issue_token!(user: @user, name: "Goals agent").token
  end

  def api(method, path, params: nil, headers: {})
    headers = headers.merge("Authorization" => "Bearer #{@token}")
    send(method, "/api/v1#{path}", params: params, headers: headers, as: :json)
    response.parsed_body
  end

  def hh(path = "") = "/households/#{@household.id}#{path}"

  test "web: a goal on any envelope saves and its sheet shows progress and the monthly figure" do
    sign_in_with_household(@user, @household)
    patch envelope_path(@school), params: { envelope: { goal_name: "School fees", goal: "500", goal_due_on: "2027-01-15" } }
    assert_redirected_to root_path
    @school.reload
    assert_equal 50_000, @school.goal_cents
    assert_equal "School fees", @school.goal_name
    assert_equal Date.new(2027, 1, 15), @school.goal_due_on

    get envelope_path(@school)
    assert_response :success
    assert_match "School fees", response.body
    assert_match "a month to get there by 15 Jan 2027", response.body
    assert_match "0 of $500.00", response.body
  end

  test "web: a date without a target comes back with an error and writes nothing" do
    sign_in_with_household(@user, @household)
    patch envelope_path(@school), params: { envelope: { goal_due_on: "2027-01-15" } }
    assert_response :unprocessable_entity
    assert_nil @school.reload.goal_due_on
  end

  test "api: set, read and clear a goal on an envelope" do
    data = api(:patch, hh("/envelopes/#{@school.id}"),
      params: { goal: "500", goal_name: "School fees", goal_due_on: "2027-01-15" },
      headers: { "Idempotency-Key" => "goal-1" })["data"]
    assert_equal 50_000, data["goal_cents"]
    assert_equal "$500.00", data["goal"]
    assert_equal "2027-01-15", data["goal_due_on"]
    assert_equal 50_000, data["goal_remaining_cents"]
    assert_equal 0, data["goal_percent"]

    row = api(:get, hh)["data"]["envelopes"].find { |e| e["id"] == @school.id }
    assert_equal 50_000, row["goal_cents"]
    assert_equal "2027-01-15", row["goal_due_on"]

    cleared = api(:patch, hh("/envelopes/#{@school.id}"), params: { goal_cents: 0 })["data"]
    assert_nil cleared["goal_cents"]
    assert_nil cleared["goal_due_on"]
    assert_equal 0, @school.reload.goal_cents
    assert_nil @school.goal_name
  end

  test "api: a garbled date is a 400 and nothing changes" do
    api(:patch, hh("/envelopes/#{@school.id}"), params: { goal: "10", goal_due_on: "next january" })
    assert_response :bad_request
    assert_equal 0, @school.reload.goal_cents
  end

  test "tenancy: another household's envelope is a 404 and its goal is untouched" do
    theirs = create_household(name: "Theirs")
    their_env = env(theirs, "Groceries")

    api(:patch, "/households/#{theirs.id}/envelopes/#{their_env.id}", params: { goal: "99" })
    assert_response :not_found

    sign_in_with_household(@user, @household)
    patch envelope_path(their_env), params: { envelope: { goal: "99" } }
    assert_response :not_found

    assert_equal 0, their_env.reload.goal_cents
  end

  test "reaching the target is celebrated once, not on every evaluation" do
    Goals::Set.call(@school, name: "Uniform", target_cents: 10_000)
    cash_in!(@household, { @school => 10_000 })
    assert_equal :reached, Goals::Progress.new(@school.reload).state

    Gamification::EvaluateJob.perform_now(@household.id)
    assert_equal 1, @household.piggy_milestones.where(envelope: @school, threshold: 100).count

    Gamification::EvaluateJob.perform_now(@household.id)
    assert_equal 1, @household.piggy_milestones.where(envelope: @school, threshold: 100).count
  end

  test "undoing a contribution drops progress" do
    cash_in!(@household, { @school => 10_000, @piggy => 5_000 })
    Goals::Set.call(@school, name: "Uniform", target_cents: 20_000)
    assert_equal 50, Goals::Progress.new(@school.reload).percent

    entry = Ledger::MoveCash.call(household: @household, user: @user,
      from_id: @piggy.id, to_id: @school.id, amount_cents: 4_000)
    assert_equal 70, Goals::Progress.new(@school.reload).percent

    Ledger::Reverse.call(household: @household, user: @user, entry_id: entry.id)
    assert_equal 50, Goals::Progress.new(@school.reload).percent
  end
end
