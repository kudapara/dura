require "test_helper"

class Ledger::WriteOffTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries, @transport = env(@household, "Groceries"), env(@household, "Transport")
    cash_in!(@household, { @groceries => 12_000, @transport => 6_000 })
  end

  def forgive!(debtor: @groceries, creditor: @transport, amount: nil, note: nil)
    Ledger::WriteOff.call(household: @household, user: @user, debtor_id: debtor.id, creditor_id: creditor.id,
      amount_cents: amount, note: note)
  end

  test "forgiving the whole IOU clears it and changes no balance" do
    spend!(@household, @groceries, 3_500, cash: @transport)
    before = balances(@household)

    entry = forgive!(note: "Agreed to let it go")

    assert_empty Ious::Calculator.new(@household).call
    assert_equal before, balances(@household), "forgiving moves no cash"
    assert_empty entry.postings
    assert_equal [ @groceries.id, @transport.id, 3_500 ],
      [ entry.write_off.debtor_envelope_id, entry.write_off.creditor_envelope_id, entry.write_off.amount_cents ]
    assert_equal "Agreed to let it go", entry.note
    assert_equal @user.id, entry.created_by_id
    assert_ledger_consistent @household
  end

  test "a partial forgiveness leaves the rest owing, and it can still be settled" do
    spend!(@household, @groceries, 3_500, cash: @transport)
    forgive!(amount: 1_000)

    assert_equal 2_500, Ious::Calculator.new(@household).owed(@groceries.id, @transport.id)

    Ledger::Settle.call(household: @household, user: @user, debtor_id: @groceries.id, creditor_id: @transport.id)
    assert_empty Ious::Calculator.new(@household).call
    assert_ledger_consistent @household
  end

  test "cannot forgive more than is owed, or a debt that doesn't exist" do
    spend!(@household, @groceries, 3_500, cash: @transport)

    error = assert_raises(Ledger::Error) { forgive!(amount: 4_000) }
    assert_match "only owes Transport $35.00", error.message
    assert_raises(Ledger::Error) { forgive!(debtor: @transport, creditor: @groceries, amount: 100) }
    assert_raises(Ledger::Error) { forgive!(amount: 0) }
    assert_equal 3_500, Ious::Calculator.new(@household).owed(@groceries.id, @transport.id)
  end

  test "borrowing again after a forgiveness starts from zero" do
    spend!(@household, @groceries, 3_500, cash: @transport)
    forgive!
    spend!(@household, @groceries, 1_000, cash: @transport)

    assert_equal 1_000, Ious::Calculator.new(@household).owed(@groceries.id, @transport.id)
  end

  test "undoing a forgiveness brings the IOU back" do
    spend!(@household, @groceries, 3_500, cash: @transport)
    entry = forgive!

    Ledger::Reverse.call(household: @household, user: @user, entry_id: entry.id)

    assert entry.reload.voided?
    assert_equal 3_500, Ious::Calculator.new(@household).owed(@groceries.id, @transport.id)
    assert_ledger_consistent @household
  end

  test "a debt on an already archived envelope can still be forgiven" do
    spend!(@household, @groceries, 3_500, cash: @transport)
    # Debts made before the archive guard existed: set it directly.
    @transport.update!(archived_at: Time.current)

    forgive!

    assert_empty Ious::Calculator.new(@household).call
  end

  test "cannot forgive with another household's envelope" do
    theirs = create_household(name: "Theirs")
    cash_in!(theirs, { env(theirs, "Groceries") => 1_000 })

    assert_raises(ActiveRecord::RecordNotFound) do
      Ledger::WriteOff.call(household: @household, user: @user, debtor_id: env(theirs, "Groceries").id,
        creditor_id: @transport.id, amount_cents: 100)
    end
  end

  test "the month summary counts what was forgiven in the month" do
    spend!(@household, @groceries, 3_500, cash: @transport)
    forgive!(amount: 1_500)

    assert_equal 1_500, Ledger::Snapshot.new(@household).forgiven_cents
  end
end
