require "test_helper"

class GamificationTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries, @transport = env(@household, "Groceries"), env(@household, "Transport")
  end

  def evaluate = Gamification::Evaluator.new(@household).call
  def earned = @household.stamps.reload.pluck(:key)

  test "first stuffing is awarded once" do
    cash_in!(@household, { @groceries => 1_000 }, electronic: 1_100)
    assert_equal [ "first_stuffing" ], evaluate.stamps.map(&:key)
    assert_empty evaluate.stamps
  end

  test "square deal and all squared up after settling every IOU" do
    cash_in!(@household, { @groceries => 5_000, @transport => 5_000 })
    spend!(@household, @groceries, 1_000, cash: @transport)
    evaluate
    assert_not_includes earned, "square_deal"

    Ledger::Settle.call(household: @household, user: @user, debtor_id: @groceries.id, creditor_id: @transport.id)
    evaluate
    assert_includes earned, "square_deal"
    assert_includes earned, "all_squared_up"
  end

  test "piggy milestones fire for the highest new threshold and reset with the goal" do
    piggy = @household.piggy
    cash_in!(@household, { piggy => 30_000 }) # 75% of 400

    result = evaluate
    assert_equal [ 75 ], result.milestones.map(&:threshold)
    assert_equal [ 25, 50, 75 ], @household.piggy_milestones.order(:threshold).pluck(:threshold)
    assert_includes earned, "piggy_halfway"
    assert_empty evaluate.milestones

    piggy.update!(goal_cents: 100_000)
    assert_equal [ 25 ], evaluate.milestones.map(&:threshold)
  end

  test "exchange hawk needs a month under 3% exchange cost" do
    cash_in!(@household, { @groceries => 10_000 }, electronic: 10_500)
    evaluate
    assert_not_includes earned, "exchange_hawk"

    cash_in!(@household, { @groceries => 30_000 }, electronic: 30_100)
    evaluate
    assert_includes earned, "exchange_hawk"
  end

  test "two-person team needs two members recording in the same week" do
    rudo = create_user("Rudo")
    @household.memberships.create!(user: rudo, role: "member")
    cash_in!(@household, { @groceries => 5_000 })
    spend!(@household, @groceries, 100, user: rudo)
    evaluate
    assert_includes earned, "two_person_team"
  end

  test "counted and correct after three matching counts" do
    cash_in!(@household, { @groceries => 5_000 })
    3.times do
      Ledger::ReconcileCount.call(household: @household, user: @user, envelope_id: @groceries.id, counted_cents: 5_000)
    end
    evaluate
    assert_includes earned, "counted_and_correct"
  end

  test "undone entries don't count" do
    entry = cash_in!(@household, { @groceries => 1_000 }, electronic: 1_100)
    Ledger::Reverse.call(household: @household, user: @user, entry_id: entry.id)
    evaluate
    assert_not_includes earned, "first_stuffing"
  end

  test "the job broadcasts celebrations" do
    cash_in!(@household, { @groceries => 1_000 })
    assert_turbo_stream_broadcasts([ @household, :ledger ]) do
      Gamification::EvaluateJob.perform_now(@household.id)
    end
  end
end
