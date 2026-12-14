require "test_helper"

class Ledger::MoveAndSettleTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries, @transport, @gas = env(@household, "Groceries"), env(@household, "Transport"), env(@household, "Gas")
    cash_in!(@household, { @groceries => 12_000, @transport => 6_000, @gas => 2_500 })
  end

  test "moving cash shifts balances and keeps totals" do
    Ledger::MoveCash.call(household: @household, user: @user, from_id: @transport.id, to_id: @household.piggy.id, amount_cents: 1_000)

    assert_equal 5_000, @transport.reload.balance_cents
    assert_equal 1_000, @household.piggy.balance_cents
    assert_ledger_consistent @household
  end

  test "a move needs two different envelopes and a positive amount" do
    assert_raises(Ledger::Error) do
      Ledger::MoveCash.call(household: @household, user: @user, from_id: @gas.id, to_id: @gas.id, amount_cents: 100)
    end
    assert_raises(Ledger::Error) do
      Ledger::MoveCash.call(household: @household, user: @user, from_id: @gas.id, to_id: @groceries.id, amount_cents: 0)
    end
  end

  test "settling repays an IOU in part and then in full" do
    spend!(@household, @groceries, 3_500, cash: @transport)

    Ledger::Settle.call(household: @household, user: @user, debtor_id: @groceries.id, creditor_id: @transport.id, amount_cents: 1_000)
    assert_equal 2_500, Ious::Calculator.new(@household).owed(@groceries.id, @transport.id)

    Ledger::Settle.call(household: @household, user: @user, debtor_id: @groceries.id, creditor_id: @transport.id)
    assert_empty Ious::Calculator.new(@household).call
    assert_equal 8_500, @groceries.reload.balance_cents
    assert_equal 6_000, @transport.reload.balance_cents
    assert_ledger_consistent @household
  end

  test "cannot settle more than is owed, or a debt that doesn't exist" do
    spend!(@household, @groceries, 3_500, cash: @transport)

    error = assert_raises(Ledger::Error) do
      Ledger::Settle.call(household: @household, user: @user, debtor_id: @groceries.id, creditor_id: @transport.id, amount_cents: 4_000)
    end
    assert_match "only owes Transport $35.00", error.message
    assert_raises(Ledger::Error) do
      Ledger::Settle.call(household: @household, user: @user, debtor_id: @transport.id, creditor_id: @groceries.id, amount_cents: 100)
    end
  end

  test "IOUs net out in both directions" do
    spend!(@household, @groceries, 3_000, cash: @transport)
    spend!(@household, @transport, 1_000, cash: @groceries)

    ious = Ious::Calculator.new(@household).call
    assert_equal 1, ious.size
    assert_equal [ @groceries.id, @transport.id, 2_000 ], [ ious[0].debtor_id, ious[0].creditor_id, ious[0].amount_cents ]
  end

  test "a plain move does not pay down an IOU" do
    spend!(@household, @groceries, 3_500, cash: @transport)
    Ledger::MoveCash.call(household: @household, user: @user, from_id: @groceries.id, to_id: @transport.id, amount_cents: 3_500)
    assert_equal 3_500, Ious::Calculator.new(@household).owed(@groceries.id, @transport.id)
  end
end
