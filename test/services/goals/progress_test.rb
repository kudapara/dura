require "test_helper"

# The arithmetic behind a savings goal: progress is the envelope's own cash,
# the monthly figure spreads what is left over the months to the date, and
# ahead/behind is measured against a straight line from the day it was set.
class Goals::ProgressTest < ActiveSupport::TestCase
  setup do
    @household = create_household(name: "Moyo family", goal_cents: 120_000)
    @piggy = @household.piggy
    @school = env(@household, "Groceries")
  end

  def put(cents, envelope = @piggy) = envelope.update_columns(balance_cents: cents)
  def progress(envelope = @piggy, today: Date.new(2026, 6, 1)) = Goals::Progress.new(envelope, today: today)

  test "no goal: nothing to measure" do
    @piggy.update_columns(goal_cents: 0, goal_due_on: nil, goal_set_on: nil)
    p = progress
    assert_not p.goal?
    assert_equal 0, p.percent
    assert_nil p.monthly_cents
    assert_nil p.state
    assert_not p.reached?
  end

  test "percent is the cash over the target, capped at 100" do
    put(30_000)
    assert_equal 25, progress.percent
    put(119_999)
    assert_equal 99, progress.percent
    put(300_000)
    assert_equal 100, progress.percent
    assert progress.reached?
  end

  test "a short envelope counts as zero, never a negative bar" do
    put(-5_000)
    assert_equal 0, progress.saved_cents
    assert_equal 0, progress.percent
  end

  test "any envelope can hold a goal, not just the piggy" do
    put(10_000, @school)
    @school.update_columns(goal_cents: 50_000)
    assert_equal 20, progress(@school).percent
    assert_equal "Groceries", @school.name
  end

  test "the monthly figure spreads what is left over the months to the date" do
    @piggy.update_columns(goal_cents: 120_000, goal_due_on: Date.new(2026, 9, 1), goal_set_on: Date.new(2026, 6, 1))
    put(30_000)
    p = progress(today: Date.new(2026, 6, 1))
    assert_equal 3, p.months_left
    assert_equal 30_000, p.monthly_cents
  end

  test "a part month counts as a month; a passed date asks for all of it now" do
    @piggy.update_columns(goal_cents: 120_000, goal_due_on: Date.new(2026, 9, 20))
    put(30_000)
    assert_equal 4, progress(today: Date.new(2026, 6, 1)).months_left
    assert_equal 22_500, progress(today: Date.new(2026, 6, 1)).monthly_cents

    @piggy.update_columns(goal_due_on: Date.new(2026, 5, 1))
    p = progress(today: Date.new(2026, 6, 1))
    assert_equal 0, p.months_left
    assert_equal 90_000, p.monthly_cents
  end

  test "no date means no monthly figure" do
    @piggy.update_columns(goal_due_on: nil)
    put(30_000)
    assert_nil progress.months_left
    assert_nil progress.monthly_cents
  end

  test "ahead or behind the straight line from the day the goal was set" do
    @piggy.update_columns(goal_cents: 120_000, goal_set_on: Date.new(2026, 6, 1), goal_due_on: Date.new(2026, 12, 1))
    put(40_000)
    p = progress(today: Date.new(2026, 9, 1))
    assert_equal 60_327, p.expected_cents
    assert_equal :behind, p.state
    assert_equal(-20_327, p.gap_cents)

    put(70_000)
    p = progress(today: Date.new(2026, 9, 1))
    assert_equal :ahead, p.state
    assert_operator p.gap_cents, :>, 0
  end

  test "reaching the target wins over being behind" do
    @piggy.update_columns(goal_cents: 120_000, goal_set_on: Date.new(2026, 6, 1), goal_due_on: Date.new(2026, 12, 1))
    put(120_000)
    assert_equal :reached, progress(today: Date.new(2026, 12, 31)).state
  end

  test "without a start date there is no line to judge against" do
    @piggy.update_columns(goal_due_on: Date.new(2026, 12, 1), goal_set_on: nil)
    put(40_000)
    assert_nil progress.expected_cents
    assert_nil progress.state
  end
end
