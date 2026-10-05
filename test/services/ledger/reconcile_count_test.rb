require "test_helper"

class Ledger::ReconcileCountTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @user = owner_of(@household)
    @gas = env(@household, "Gas")
    cash_in!(@household, { @gas => 2_500 })
  end

  def count!(cents, reason: nil)
    Ledger::ReconcileCount.call(household: @household, user: @user, envelope_id: @gas.id, counted_cents: cents, reason: reason)
  end

  test "a matching count records the count and no entry" do
    count = count!(2_500)
    assert count.matched?
    assert_nil count.entry
    assert_equal 1, @household.entries.count
  end

  test "a short count needs a reason and books an adjustment" do
    assert_raises(Ledger::Error) { count!(2_200) }

    count = count!(2_200, reason: "lost")
    assert_equal(-300, count.difference_cents)
    assert_equal "adjustment", count.entry.kind
    assert_equal 2_200, @gas.reload.balance_cents
    assert_ledger_consistent @household
  end

  test "found extra cash increases the balance" do
    count!(3_000, reason: "found_extra")
    assert_equal 3_000, @gas.reload.balance_cents
  end

  test "rejects negative counts and unknown reasons" do
    assert_raises(Ledger::Error) { count!(-1) }
    assert_raises(Ledger::Error) { count!(100, reason: "stolen by aliens") }
  end
end
