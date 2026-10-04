require "test_helper"

class Ledger::RecordSpendTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @groceries, @transport = env(@household, "Groceries"), env(@household, "Transport")
    cash_in!(@household, { @groceries => 12_000, @transport => 6_000 })
  end

  test "a normal spend takes cash from its own envelope" do
    entry = spend!(@household, @groceries, 3_500, note: "Bread & milk")

    assert_equal 8_500, @groceries.reload.balance_cents
    assert_not entry.spend.borrowed?
    assert_equal "Bread & milk", entry.note
    assert_empty Ious::Calculator.new(@household).call
    assert_ledger_consistent @household
  end

  test "spending with another envelope's cash creates an IOU" do
    spend!(@household, @groceries, 3_500, cash: @transport)

    assert_equal 12_000, @groceries.reload.balance_cents
    assert_equal 2_500, @transport.reload.balance_cents
    ious = Ious::Calculator.new(@household).call
    assert_equal [ [ @groceries.id, @transport.id, 3_500 ] ], ious.map { [ it.debtor_id, it.creditor_id, it.amount_cents ] }
    assert_equal 3_500, Ledger::Snapshot.new(@household).spent_cents(@groceries)
    assert_equal 0, Ledger::Snapshot.new(@household).spent_cents(@transport)
    assert_ledger_consistent @household
  end

  test "overspending an envelope is allowed and shows as negative" do
    spend!(@household, @groceries, 15_000)
    assert_equal(-3_000, @groceries.reload.balance_cents)
    assert_ledger_consistent @household
  end

  test "rejects non-positive amounts, the piggy and archived envelopes" do
    assert_raises(Ledger::Error) { spend!(@household, @groceries, 0) }
    assert_raises(Ledger::Error) { spend!(@household, @groceries, -100) }
    assert_raises(Ledger::Error) { spend!(@household, @household.piggy, 100) }
    gas = env(@household, "Gas")
    gas.archive!
    assert_raises(Ledger::Error) { spend!(@household, gas, 100) }
  end

  test "notes are encrypted at rest" do
    entry = spend!(@household, @groceries, 100, note: "Secret shopping")
    raw = Entry.connection.select_value("SELECT note FROM entries WHERE id = #{entry.id}")
    assert_not_includes raw, "Secret shopping"
    assert_equal "Secret shopping", entry.reload.note
  end
end
