require "test_helper"

class Ledger::RecordCashInTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @groceries, @transport, @piggy = env(@household, "Groceries"), env(@household, "Transport"), @household.piggy
  end

  test "stuffs envelopes and books the exchange cost" do
    entry = cash_in!(@household, { @groceries => 12_000, @transport => 6_000, @piggy => 22_000 }, electronic: 42_000)

    assert_equal "cash_in", entry.kind
    assert_equal({ "Groceries" => 12_000, "Transport" => 6_000, "Piggy bank" => 22_000 },
      balances(@household).select { |_, v| v.nonzero? })
    assert_equal 2_000, entry.cash_in.electronic_cents - entry.cash_in.cash_cents
    postings = entry.postings.to_h { |p| [ "#{p.account_type}:#{p.account_id}", p.amount_cents ] }
    assert_equal(-42_000, postings["External:income"])
    assert_equal 2_000, postings["External:exchange_cost"]
    assert_ledger_consistent @household
  end

  test "splits must add up to the cash in hand" do
    error = assert_raises(Ledger::Error) do
      Ledger::RecordCashIn.call(household: @household, user: owner_of(@household),
        funding_source_id: @household.funding_sources.first.id, cash_cents: 10_000,
        splits: { @groceries.id => 6_000 })
    end
    assert_match "Splits add up to $60.00 but you have $100.00", error.message
    assert_equal 0, @household.entries.count
  end

  test "rejects zero cash and negative splits" do
    source = @household.funding_sources.first.id
    user = owner_of(@household)
    assert_raises(Ledger::Error) do
      Ledger::RecordCashIn.call(household: @household, user: user, funding_source_id: source, cash_cents: 0, splits: {})
    end
    assert_raises(Ledger::Error) do
      Ledger::RecordCashIn.call(household: @household, user: user, funding_source_id: source, cash_cents: 100,
        splits: { @groceries.id => 200, @transport.id => -100 })
    end
  end

  test "cannot stuff another household's envelope" do
    other = create_household(name: "Other")
    assert_raises(ActiveRecord::RecordNotFound) do
      Ledger::RecordCashIn.call(household: @household, user: owner_of(@household),
        funding_source_id: @household.funding_sources.first.id, cash_cents: 1_000,
        splits: { env(other, "Groceries").id => 1_000 })
    end
    assert_equal 0, env(other, "Groceries").balance_cents
  end

  test "cannot use another household's funding source" do
    other = create_household(name: "Other")
    assert_raises(ActiveRecord::RecordNotFound) do
      Ledger::RecordCashIn.call(household: @household, user: owner_of(@household),
        funding_source_id: other.funding_sources.first.id, cash_cents: 1_000, splits: { @groceries.id => 1_000 })
    end
  end
end
