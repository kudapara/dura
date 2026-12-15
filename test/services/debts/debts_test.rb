require "test_helper"

# Debts are records, not money: every change writes history and none touches
# an envelope, except a payment that is also recorded as a spend.
class Debts::DebtsTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 12, 14, 12)
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 50_000 })
    @debt = Debts::Add.call(household: @household, user: @rudo,
      attributes: { name: "Edgars", kind: "store_account", balance: "300", rate: "0", minimum_payment: "50" })
  end

  teardown { travel_back }

  test "adding writes the first history line and moves nothing" do
    assert_equal 30_000, @debt.balance_cents
    event = @debt.events.sole
    assert_equal "added", event.kind
    assert_equal 30_000, event.balance_after_cents
    assert_equal Date.new(2026, 12, 14), event.occurred_on
    assert_equal "Rudo added it with $300.00 owed", event.summary
    assert_equal 1, @household.entries.count, "only the cash-in"
  end

  test "a payment brings the balance down, keeps history and leaves the envelopes alone" do
    before = balances(@household)
    event = Debts::Pay.call(debt: @debt, user: @rudo, amount_cents: 5_000, note: "December")
    assert_equal 25_000, @debt.reload.balance_cents
    assert_equal [ 5_000, 25_000, "December" ], [ event.amount_cents, event.balance_after_cents, event.note ]
    assert_nil event.entry
    assert_equal "Rudo paid $50.00; $250.00 left", event.summary
    assert_equal before, balances(@household)
    assert_equal 1, @household.entries.count
  end

  test "a payment can also be recorded as a spend through the ledger" do
    event = Debts::Pay.call(debt: @debt, user: @rudo, amount_cents: 5_000, record_spend_from: @groceries.id)
    entry = event.entry
    assert_equal "spend", entry.kind
    assert_equal 5_000, entry.spend.amount_cents
    assert_equal @groceries.id, entry.spend.budget_envelope_id
    assert_equal "Debt payment: Edgars", entry.note
    assert_equal 45_000, @groceries.reload.balance_cents
    assert_match "also recorded as a spend", event.summary
    assert_ledger_consistent(@household)
  end

  test "a failed spend records no payment either" do
    other = create_household(name: "Other")
    assert_raises(ActiveRecord::RecordNotFound) do
      Debts::Pay.call(debt: @debt, user: @rudo, amount_cents: 5_000, record_spend_from: env(other, "Groceries").id)
    end
    assert_equal 30_000, @debt.reload.balance_cents
    assert_equal 1, @debt.events.count
  end

  test "paying it all marks it paid off; refuses more than is owed, nothing, or a closed debt" do
    error = assert_raises(Ledger::Error) { Debts::Pay.call(debt: @debt, user: @rudo, amount_cents: 30_001) }
    assert_match "more than the $300.00 owed", error.message
    assert_raises(Ledger::Error) { Debts::Pay.call(debt: @debt, user: @rudo, amount_cents: 0) }
    assert_raises(Ledger::Error) { Debts::Pay.call(debt: @debt, user: @rudo, amount_cents: nil) }

    Debts::Pay.call(debt: @debt, user: @rudo, amount_cents: 30_000)
    assert @debt.reload.paid_off?
    assert_not_nil @debt.closed_at
    assert_equal %w[added payment paid_off], @debt.events.map(&:kind)
    error = assert_raises(Ledger::Error) { Debts::Pay.call(debt: @debt, user: @rudo, amount_cents: 100) }
    assert_match "paid off", error.message
  end

  test "a balance correction is kept in the history; zero marks it paid off" do
    event = Debts::CorrectBalance.call(debt: @debt, user: @rudo, balance_cents: 32_500, note: "Statement")
    assert_equal [ "corrected", 2_500, 32_500 ], [ event.kind, event.amount_cents, event.balance_after_cents ]
    assert_equal "Rudo corrected the balance to $325.00", event.summary
    assert_raises(Ledger::Error) { Debts::CorrectBalance.call(debt: @debt, user: @rudo, balance_cents: 32_500) }
    assert_raises(Ledger::Error) { Debts::CorrectBalance.call(debt: @debt, user: @rudo, balance_cents: -1) }
    Debts::CorrectBalance.call(debt: @debt, user: @rudo, balance_cents: 0)
    assert @debt.reload.paid_off?
  end

  test "mark paid off zeroes the balance in the history; archive keeps it; reopen brings it back" do
    Debts::Close.call(debt: @debt, user: @rudo, as: "paid_off")
    assert @debt.reload.paid_off?
    assert_equal 0, @debt.balance_cents
    assert_equal [ "corrected", -30_000 ], [ @debt.events[-2].kind, @debt.events[-2].amount_cents ]
    Debts::Reopen.call(debt: @debt, user: @rudo)
    assert @debt.reload.active?

    Debts::CorrectBalance.call(debt: @debt, user: @rudo, balance_cents: 10_000)
    Debts::Close.call(debt: @debt, user: @rudo, as: "archived")
    assert @debt.reload.archived?
    assert_equal 10_000, @debt.balance_cents
    assert_raises(Ledger::Error) { Debts::Reopen.call(debt: Debts::Reopen.call(debt: @debt, user: @rudo), user: @rudo) }
    assert_raises(Ledger::Error) { Debts::Close.call(debt: @debt, user: @rudo, as: "deleted") }
  end

  test "editing details never changes the balance" do
    Debts::Edit.call(debt: @debt, user: @rudo, attributes: { name: "Edgars card", rate: "18", balance_cents: 1, minimum_payment: "40" })
    @debt.reload
    assert_equal [ "Edgars card", 1_800, 4_000, 30_000 ], [ @debt.name, @debt.rate_bps, @debt.minimum_payment_cents, @debt.balance_cents ]
  end

  test "only members can change a debt" do
    stranger = create_user("Stranger")
    assert_raises(Ledger::Error) { Debts::Pay.call(debt: @debt, user: stranger, amount_cents: 100) }
    assert_raises(Ledger::Error) { Debts::Close.call(debt: @debt, user: stranger, as: "archived") }
  end

  test "preferences are remembered per household" do
    prefs = Debts::SavePreferences.call(household: @household, strategy: "smallest_balance", extra_cents: 7_500)
    assert prefs.persisted?
    assert_equal [ "smallest_balance", 7_500 ], [ @household.reload.debt_plan.strategy, @household.debt_plan.extra_cents ]
    Debts::SavePreferences.call(household: @household, extra_cents: 0)
    assert_equal [ "smallest_balance", 0 ], [ @household.reload.debt_plan.strategy, @household.debt_plan.extra_cents ]
    assert_raises(Ledger::Error) { Debts::SavePreferences.call(household: @household, strategy: "biggest") }
    assert_raises(Ledger::Error) { Debts::SavePreferences.call(household: @household, extra_cents: -1) }
    assert_equal 1, DebtPlan.where(household: @household).count
    assert_nil create_household(name: "Other").debt_plan, "another household keeps its own"
  end
end
