require "test_helper"

# The one write path for a savings goal: target, name and date on the envelope
# itself, milestones reset with a new target, and the plan line restarted
# whenever the plan changes.
class Goals::SetTest < ActiveSupport::TestCase
  setup do
    @household = create_household(name: "Moyo family", goal_cents: 40_000)
    @piggy = @household.piggy
    @school = env(@household, "Groceries")
  end

  test "sets the name, target and date and starts the plan line today" do
    Goals::Set.call(@school, name: "  School fees ", target_cents: 50_000, due_on: "2027-01-15")
    @school.reload
    assert_equal 50_000, @school.goal_cents
    assert_equal "School fees", @school.goal_name
    assert_equal Date.new(2027, 1, 15), @school.goal_due_on
    assert_equal @household.today, @school.goal_set_on
    assert @school.goal?
  end

  test "changing the target resets the milestones" do
    @household.piggy_milestones.create!(envelope: @piggy, goal_cents: 40_000, threshold: 25, reached_at: Time.current)
    Goals::Set.call(@piggy, name: "New goal", target_cents: 80_000)
    assert_empty @household.piggy_milestones.where(envelope: @piggy)
  end

  test "keeping the same plan keeps the plan line" do
    @piggy.update_columns(goal_set_on: Date.new(2026, 1, 1))
    Goals::Set.call(@piggy, name: @piggy.goal_name, target_cents: @piggy.goal_cents, due_on: nil)
    assert_equal Date.new(2026, 1, 1), @piggy.reload.goal_set_on
  end

  test "a new date restarts the plan line" do
    @piggy.update_columns(goal_set_on: Date.new(2026, 1, 1))
    Goals::Set.call(@piggy, name: @piggy.goal_name, target_cents: @piggy.goal_cents, due_on: Date.new(2027, 1, 1))
    assert_equal @household.today, @piggy.reload.goal_set_on
  end

  test "clearing the target clears its name, date and plan line" do
    Goals::Set.call(@school, name: "Trip", target_cents: 10_000, due_on: "2027-01-01")
    Goals::Set.call(@school, name: "Trip", target_cents: 0)
    @school.reload
    assert_equal 0, @school.goal_cents
    assert_nil @school.goal_name
    assert_nil @school.goal_due_on
    assert_nil @school.goal_set_on
  end

  test "a date without a target is refused and nothing is written" do
    result = Goals::Set.call(@school, name: "Trip", target_cents: 0, due_on: "2027-01-01")
    assert result.errors.any?
    assert_includes result.errors.attribute_names, :goal_due_on
    assert_nil @school.reload.goal_due_on
  end

  test "a garbled date is treated as no date, never a crash" do
    Goals::Set.call(@school, name: "Trip", target_cents: 10_000, due_on: "next january")
    assert_nil @school.reload.goal_due_on
    assert_equal 10_000, @school.goal_cents
  end
end
