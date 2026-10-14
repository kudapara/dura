require "test_helper"

# Ledger::PayAllowance: a household spend and a pocket cash-in, written and
# undone together, with nothing about the pocket visible from the household.
class PayAllowanceTest < ActiveSupport::TestCase
  setup do
    @household = create_household(name: "Kuda & family")
    @kuda = owner_of(@household)
    @rudo = create_user("Rudo")
    @household.memberships.create!(user: @rudo, role: "member")
    @groceries = env(@household, "Groceries")
    @fun = env(@household, "Transport")
    cash_in!(@household, { @groceries => 10_000, @fun => 5_000 })
  end

  def pay!(amount = 2_500, recipient: @kuda, user: @rudo, cash: @fun, budget: nil, **opts)
    Ledger::PayAllowance.call(household: @household, user: user, recipient_id: recipient.id, amount_cents: amount,
      cash_envelope_id: cash.id, budget_envelope_id: budget&.id, **opts)
  end

  test "pays the household spend and the pocket cash-in in one go" do
    entry = pay!(2_500, note: "October")

    assert_equal "spend", entry.kind
    assert_equal @household, entry.household
    assert_equal "Allowance → Kuda: October", entry.note
    assert_equal "allowance", entry.spend.category
    assert_equal 2_500, @fun.reload.balance_cents

    pocket = @kuda.reload.pocket
    assert pocket.pocket?
    assert_equal "Private", pocket.name
    assert_equal [ @kuda ], pocket.users.to_a
    assert_equal @household.currency_code, pocket.currency_code
    spending = env(pocket, "Spending")
    assert_equal 2_500, spending.balance_cents

    cash_in = pocket.entries.sole
    assert_equal "cash_in", cash_in.kind
    assert_equal @kuda, cash_in.created_by, "the pocket's book is written as its owner"
    assert_equal "Allowance from Kuda & family", cash_in.cash_in.funding_source.name
    assert_equal 2_500, cash_in.cash_in.electronic_cents
    assert_equal 0, cash_in.cash_in.exchange_cost_cents

    transfer = AllowanceTransfer.sole
    assert_equal [ entry, cash_in, @kuda, pocket, @rudo ],
      [ transfer.spend_entry, transfer.cash_in_entry, transfer.recipient, transfer.pocket, transfer.created_by ]
    assert_ledger_consistent(@household)
    assert_ledger_consistent(pocket)
  end

  test "a second allowance reuses the pocket and its funding source" do
    pay!(1_000)
    pay!(1_500, user: @kuda)
    pocket = @kuda.reload.pocket
    assert_equal 1, Household.where(pocket_owner: @kuda).count
    assert_equal 2_500, env(pocket, "Spending").balance_cents
    assert_equal 1, pocket.funding_sources.where("name LIKE 'Allowance from%'").count
  end

  test "budget and cash can be different envelopes (an IOU, like any spend)" do
    entry = pay!(1_000, cash: @groceries, budget: @fun)
    assert_equal @fun.id, entry.spend.budget_envelope_id
    assert_equal @groceries.id, entry.spend.cash_envelope_id
    assert entry.spend.borrowed?
  end

  test "undoing the household spend also undoes the pocket cash-in" do
    entry = pay!(2_500)
    pocket = @kuda.reload.pocket
    Ledger::Reverse.call(household: @household, user: @rudo, entry_id: entry.id)

    assert entry.reload.voided?
    assert AllowanceTransfer.sole.cash_in_entry.voided?
    assert_equal 5_000, @fun.reload.balance_cents
    assert_equal 0, env(pocket, "Spending").balance_cents
    assert_equal @kuda, pocket.entries.where.not(reversed_entry_id: nil).sole.created_by
    assert_ledger_consistent(@household)
    assert_ledger_consistent(pocket)
  end

  test "undo works even after the pocket spent the cash (the envelope just goes short)" do
    entry = pay!(2_500)
    pocket = @kuda.reload.pocket
    spend!(pocket, env(pocket, "Spending"), 2_000, user: @kuda)
    Ledger::Reverse.call(household: @household, user: @rudo, entry_id: entry.id)
    assert_equal(-2_000, env(pocket, "Spending").balance_cents)
    assert_ledger_consistent(pocket)
  end

  test "the pocket can't undo its half alone" do
    pay!(2_500)
    pocket = @kuda.reload.pocket
    cash_in = pocket.entries.sole
    error = assert_raises(Ledger::Error) { Ledger::Reverse.call(household: pocket, user: @kuda, entry_id: cash_in.id) }
    assert_match "Undo it there", error.message
    assert_not cash_in.reload.voided?
  end

  test "an allowance can't be edited, only undone" do
    entry = pay!(2_500)
    error = assert_raises(Ledger::Error) do
      Ledger::ReviseSpend.call(household: @household, user: @rudo, entry_id: entry.id, amount_cents: 100)
    end
    assert_match "can't be edited", error.message
    assert_not entry.reload.voided?
  end

  test "if the pocket side fails the undo rolls back and says nothing about the pocket" do
    entry = pay!(2_500)
    cash_in = AllowanceTransfer.sole.cash_in_entry
    # The pocket-side reversal fails with a message that names its balance.
    original = Ledger::Reverse.instance_method(:as_allowance_link)
    Ledger::Reverse.define_method(:as_allowance_link) { raise Ledger::Error, "Spending has $25.00 left." }
    error = assert_raises(Ledger::Error) { Ledger::Reverse.call(household: @household, user: @rudo, entry_id: entry.id) }
    assert_equal "Couldn't undo the allowance. Nothing changed; try again.", error.message
    assert_not entry.reload.voided?
    assert_not cash_in.reload.voided?
    assert_equal 2_500, @fun.reload.balance_cents
  ensure
    Ledger::Reverse.define_method(:as_allowance_link, original) if original
    Ledger::Reverse.send(:private, :as_allowance_link)
  end

  test "atomic: a refused pocket side writes nothing anywhere" do
    pocket = Users::Pocket.find_or_create_for(@kuda, like: @household)
    pocket.update!(currency_code: "ZAR", currency_symbol: "R")

    error = assert_raises(Ledger::Error) { pay!(2_500) }
    assert_equal "Kuda's allowance can't be recorded from Kuda & family.", error.message, "nothing about the pocket"
    assert_equal 5_000, @fun.reload.balance_cents
    assert_equal 1, @household.entries.count
    assert_empty pocket.entries
    assert_empty AllowanceTransfer.all

    own = assert_raises(Ledger::Error) { pay!(2_500, user: @kuda) }
    assert_match "different currency", own.message, "the recipient paying themselves gets the real reason"
  end

  test "the recipient must be a member of the paying household" do
    stranger = create_user("Tendai")
    error = assert_raises(Ledger::Error) { pay!(1_000, recipient: stranger) }
    assert_equal "Pick someone in Kuda & family.", error.message
    assert_nil stranger.reload.pocket, "no pocket is created for a non-member"
    assert_equal 1, @household.entries.count
  end

  test "amount must be positive and the envelope must be the household's" do
    assert_raises(Ledger::Error) { pay!(0) }
    other = create_household(name: "Other")
    assert_raises(ActiveRecord::RecordNotFound) { pay!(100, cash: env(other, "Groceries")) }
    assert_nil @kuda.reload.pocket
  end

  test "allowances aren't paid from a pocket" do
    pocket = Users::Pocket.find_or_create_for(@kuda, like: @household)
    error = assert_raises(Ledger::Error) do
      Ledger::PayAllowance.call(household: pocket, user: @kuda, recipient_id: @kuda.id, amount_cents: 100,
        cash_envelope_id: env(pocket, "Spending").id)
    end
    assert_match "shared household", error.message
  end

  test "allowances aren't paid from the sample household; no real pocket appears" do
    demo = Households::DemoBuilder.call(user: @kuda)
    envelope = demo.envelopes.spendable.find { |e| e.balance_cents.positive? }
    error = assert_raises(Ledger::Error) do
      Ledger::PayAllowance.call(household: demo, user: @kuda, recipient_id: @kuda.id, amount_cents: 100,
        cash_envelope_id: envelope.id)
    end
    assert_match "sample household", error.message
    assert_nil @kuda.reload.pocket
    assert_empty AllowanceTransfer.all
    assert_not Spend.where(category: "allowance").exists?, "nothing written in the sample household either"
  end
end
