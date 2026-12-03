require "test_helper"

class EnvelopeTest < ActiveSupport::TestCase
  test "archiving requires an empty envelope" do
    household = create_household
    groceries = env(household, "Groceries")
    cash_in!(household, { groceries => 1000 })

    error = assert_raises(Ledger::Error) { groceries.reload.archive! }
    assert_match "Empty it first", error.message
  end

  test "the piggy cannot be archived" do
    household = create_household
    assert_raises(Ledger::Error) { household.piggy.archive! }
  end

  test "an envelope in an open IOU cannot be archived until it is forgiven" do
    household = create_household
    groceries, transport = env(household, "Groceries"), env(household, "Transport")
    cash_in!(household, { transport => 500 })
    spend!(household, groceries, 500, cash: transport)

    error = assert_raises(Ledger::Error) { transport.reload.archive! }
    assert_match "Settle or forgive", error.message

    Ledger::WriteOff.call(household: household, user: owner_of(household), debtor_id: groceries.id,
      creditor_id: transport.id)
    transport.reload.archive!
    assert transport.archived?
  end

  test "an empty envelope archives and leaves the table" do
    household = create_household
    gas = env(household, "Gas")
    gas.archive!
    assert_not_includes household.envelopes.spendable, gas
  end
end
