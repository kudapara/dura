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

  test "an empty envelope archives and leaves the table" do
    household = create_household
    gas = env(household, "Gas")
    gas.archive!
    assert_not_includes household.envelopes.spendable, gas
  end
end
