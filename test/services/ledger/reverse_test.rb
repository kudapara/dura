require "test_helper"

class Ledger::ReverseTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries, @transport = env(@household, "Groceries"), env(@household, "Transport")
    @cash_in = cash_in!(@household, { @groceries => 12_000, @transport => 6_000 })
  end

  def reverse!(entry)
    Ledger::Reverse.call(household: @household, user: @user, entry_id: entry.id)
  end

  test "undo writes a mirror entry and voids the original" do
    spend = spend!(@household, @groceries, 3_500)
    reversal = reverse!(spend)

    assert spend.reload.voided?
    assert_equal spend.id, reversal.reversed_entry_id
    assert_equal 12_000, @groceries.reload.balance_cents
    assert_equal 2, @household.entries.where(kind: "spend").count, "entries are never deleted"
    assert_not_includes @household.entries.live, spend
    assert_not_includes @household.entries.live, reversal
    assert_ledger_consistent @household
  end

  test "undoing a borrowed spend clears the IOU and the budget usage" do
    spend = spend!(@household, @groceries, 3_500, cash: @transport)
    reverse!(spend)

    assert_empty Ious::Calculator.new(@household).call
    assert_equal 0, Ledger::Snapshot.new(@household).spent_cents(@groceries)
  end

  test "undoing a settle brings the IOU back" do
    spend!(@household, @groceries, 3_500, cash: @transport)
    settle = Ledger::Settle.call(household: @household, user: @user, debtor_id: @groceries.id, creditor_id: @transport.id)
    reverse!(settle)

    assert_equal 3_500, Ious::Calculator.new(@household).owed(@groceries.id, @transport.id)
    assert_ledger_consistent @household
  end

  test "undoing a cash in removes its exchange cost" do
    reverse!(@cash_in)
    assert_equal 0, Ledger::Snapshot.new(@household).exchange_cost_cents
    assert_equal({}, balances(@household).select { |_, v| v.nonzero? })
  end

  test "cannot undo twice or undo an undo" do
    spend = spend!(@household, @groceries, 100)
    reversal = reverse!(spend)

    assert_raises(Ledger::Error) { reverse!(spend) }
    assert_raises(Ledger::Error) { reverse!(reversal) }
  end

  test "cannot reverse another household's entry" do
    other = create_household(name: "Other")
    foreign = cash_in!(other, { env(other, "Groceries") => 500 })
    assert_raises(ActiveRecord::RecordNotFound) { reverse!(foreign) }
    assert_not foreign.reload.voided?
  end

  test "editing a spend reverses and re-creates it atomically" do
    spend = spend!(@household, @groceries, 3_500, cash: @transport, note: "Bread")
    revised = Ledger::ReviseSpend.call(household: @household, user: @user, entry_id: spend.id, amount_cents: 2_000)

    assert spend.reload.voided?
    assert_equal 2_000, revised.spend.amount_cents
    assert_equal @transport.id, revised.spend.cash_envelope_id
    assert_equal "Bread", revised.note
    assert_equal spend.occurred_at.to_i, revised.occurred_at.to_i
    assert_equal 2_000, Ious::Calculator.new(@household).owed(@groceries.id, @transport.id)
    assert_ledger_consistent @household
  end

  test "a failed edit leaves the original untouched" do
    spend = spend!(@household, @groceries, 3_500)
    assert_raises(Ledger::Error) do
      Ledger::ReviseSpend.call(household: @household, user: @user, entry_id: spend.id, amount_cents: 0)
    end
    assert_not spend.reload.voided?
    assert_equal 8_500, @groceries.reload.balance_cents
  end
end
