require "test_helper"

# Multi-currency slice 6: everything that could carry money from one
# currency to another refuses, with a message that points at Change money,
# and never leaks anything about a private pocket.
class Ledger::CurrencyGuardsTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 10, 28, 12)
    @household = create_household(name: "Moyo family", goal_cents: 300_000)
    @rudo = owner_of(@household)
    @tendai = create_user("Tendai")
    @household.memberships.create!(user: @tendai, role: "member")
    @piggy = @household.piggy
    @groceries = env(@household, "Groceries")
    @zig = @household.envelopes.create!(name: "ZiG notes", currency_code: "ZWG")
    @zig_food = @household.envelopes.create!(name: "ZiG food", currency_code: "ZWG")
    cash_in!(@household, { @piggy => 250_000, @groceries => 20_000 })
    cash_in!(@household, { @zig => 90_000 })
  end

  teardown { travel_back }

  def move!(from, to, amount = 1_000)
    Ledger::MoveCash.call(household: @household, user: @rudo, from_id: from.id, to_id: to.id, amount_cents: amount)
  end

  test "R15: the piggy only takes its own currency; moves between currencies are refused" do
    error = assert_raises(Ledger::Error) { move!(@zig, @piggy) }
    assert_match "Change the money first", error.message
    assert_raises(Ledger::Error) { move!(@groceries, @zig) }
    move!(@zig, @zig_food)
    assert_equal 1_000, @zig_food.reload.balance_cents
    assert_ledger_consistent @household
  end

  test "R14 / AE6: a mixed-currency IOU from a bad import is never an amount, and can't be settled or forgiven" do
    spend = spend!(@household, @zig_food, 500, cash: @zig)
    spend.spend.update_columns(budget_envelope_id: @groceries.id) # the bad import
    assert_empty Ious::Calculator.new(@household).call
    assert_raises(Ledger::Error) do
      Ledger::Settle.call(household: @household, user: @rudo, debtor_id: @groceries.id, creditor_id: @zig.id, amount_cents: 100)
    end
    assert_raises(Ledger::Error) do
      Ledger::WriteOff.call(household: @household, user: @rudo, debtor_id: @groceries.id, creditor_id: @zig.id)
    end
  end

  test "a same-currency IOU in a second currency works as it always has" do
    spend!(@household, @zig_food, 500, cash: @zig)
    iou = Ious::Calculator.new(@household).call.sole
    assert_equal [ @zig_food.id, @zig.id, 500 ], [ iou.debtor_id, iou.creditor_id, iou.amount_cents ]
    Ledger::Settle.call(household: @household, user: @rudo, debtor_id: @zig_food.id, creditor_id: @zig.id)
    assert_empty Ious::Calculator.new(@household).call
  end

  test "R12: a cash-in's splits are all in one currency" do
    error = assert_raises(Ledger::Error) { cash_in!(@household, { @groceries => 100, @zig => 3_000 }) }
    assert_match "Cash in one currency at a time", error.message
  end

  test "R12 / F2: a cash-in from Rand into USD cash carries the rate, not an exchange cost" do
    entry = Ledger::RecordCashIn.call(household: @household, user: @rudo, funding_source_id: @household.funding_sources.first.id,
      electronic_cents: 100_000, electronic_currency_code: "ZAR", cash_cents: 5_400, splits: { @groceries.id => 5_400 })
    assert_equal [ "USD", "ZAR" ], [ entry.cash_in.currency_code, entry.cash_in.electronic_currency_code ]
    assert entry.cash_in.cross_currency?
    assert_equal 0, entry.cash_in.exchange_cost_cents
    sums = entry.postings.group_by(&:currency_code).transform_values { |ps| ps.sum(&:amount_cents) }
    assert_equal({ "ZAR" => 0, "USD" => 0 }, sums)
    assert_nil entry.postings.find { it.account_id == "exchange_cost" }
    assert_equal 25_400, @groceries.reload.balance_cents
    assert_ledger_consistent @household
    assert_equal 0, Ledger::Snapshot.new(@household).exchange_cost_cents
  end

  test "a cross-currency cash-in needs the electronic amount" do
    assert_raises(Ledger::Error) do
      Ledger::RecordCashIn.call(household: @household, user: @rudo, funding_source_id: @household.funding_sources.first.id,
        electronic_currency_code: "ZAR", cash_cents: 5_400, splits: { @groceries.id => 5_400 })
    end
  end

  test "R16 / AE10: an allowance from a ZiG envelope to a USD pocket is refused with today's message" do
    error = assert_raises(Ledger::Error) do
      Ledger::PayAllowance.call(household: @household, user: @rudo, recipient_id: @tendai.id, amount_cents: 1_000,
        cash_envelope_id: @zig.id)
    end
    assert_equal "Tendai's allowance can't be recorded from Moyo family.", error.message
    assert_equal 90_000, @zig.reload.balance_cents
    assert_equal 0, @tendai.reload.pocket&.entries.to_a.size

    own = assert_raises(Ledger::Error) do
      Ledger::PayAllowance.call(household: @household, user: @tendai, recipient_id: @tendai.id, amount_cents: 1_000, cash_envelope_id: @zig.id)
    end
    assert_match "different currency", own.message
  end

  test "an allowance in the home currency still goes through" do
    Ledger::PayAllowance.call(household: @household, user: @rudo, recipient_id: @tendai.id, amount_cents: 1_000, cash_envelope_id: @groceries.id)
    assert_equal 1_000, env(@tendai.reload.pocket, "Spending").balance_cents
  end

  test "R17: a joint loan goes only into an envelope of the piggy's currency, and is repaid in it" do
    error = assert_raises(Ledger::Error) do
      Loans::Request.call(household: @household, user: @rudo, kind: :joint, principal_cents: 8_000, months: 2,
        rate_bps: 0, purpose: "Stove", destination_envelope_id: @zig.id)
    end
    assert_match "A piggy loan is in US dollar", error.message

    loan = Loans::Request.call(household: @household, user: @rudo, kind: :joint, principal_cents: 8_000, months: 2,
      rate_bps: 0, purpose: "Stove", destination_envelope_id: @groceries.id)
    Loans::Approve.call(loan: loan, user: @tendai)
    error = assert_raises(Ledger::Error) do
      Loans::Repay.call(loan: loan.reload, user: @rudo, amount_cents: 1_000, from_envelope_id: @zig.id)
    end
    assert_match "Repayments go back to the piggy in US dollar", error.message
    Loans::Repay.call(loan: loan.reload, user: @rudo, amount_cents: 1_000, from_envelope_id: @groceries.id)
    assert_equal 250_000 - 8_000 + 1_000, @piggy.reload.balance_cents
  end

  test "a count in a ZiG envelope books its adjustment in ZiG" do
    count = Ledger::ReconcileCount.call(household: @household, user: @rudo, envelope_id: @zig.id, counted_cents: 89_000, reason: "lost")
    assert_equal [ "ZWG" ], count.entry.postings.map(&:currency_code).uniq
    assert_ledger_consistent @household
  end
end
