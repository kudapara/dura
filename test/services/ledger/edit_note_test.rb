require "test_helper"

# A note-only edit: the memo changes, the money does not.
class Ledger::EditNoteTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries, @transport = env(@household, "Groceries"), env(@household, "Transport")
    cash_in!(@household, { @groceries => 12_000, @transport => 6_000 })
    @move = Ledger::MoveCash.call(household: @household, user: @user, from_id: @groceries.id, to_id: @transport.id,
      amount_cents: 1_000, note: "Uniform fund")
  end

  test "changes the note in place and leaves postings and balances alone" do
    balances = [ @groceries.reload.balance_cents, @transport.reload.balance_cents ]
    postings = @move.postings.order(:id).pluck(:account_type, :account_id, :amount_cents)

    entry = Ledger::EditNote.call(household: @household, user: @user, entry_id: @move.id, note: "  Uniform, corrected  ")

    assert_equal @move.id, entry.id
    assert_equal "Uniform, corrected", @move.reload.note
    assert_equal balances, [ @groceries.reload.balance_cents, @transport.reload.balance_cents ]
    assert_equal postings, @move.postings.order(:id).pluck(:account_type, :account_id, :amount_cents)
    assert_ledger_consistent @household
  end

  test "keeps who changed it, when, and what it said before" do
    @household.memberships.create!(user: create_user("Tendai"), role: "member")
    tendai = @household.users.find_by!(first_name: "Tendai")

    Ledger::EditNote.call(household: @household, user: tendai, entry_id: @move.id, note: "For school")

    edit = @move.note_edits.sole
    assert_equal tendai, edit.user
    assert_equal @household, edit.household
    assert_equal "Uniform fund", edit.previous_note
    assert_in_delta Time.current, edit.created_at, 60
  end

  test "an empty note clears it, and an unchanged note records nothing" do
    Ledger::EditNote.call(household: @household, user: @user, entry_id: @move.id, note: "Uniform fund")
    assert_empty @move.note_edits

    Ledger::EditNote.call(household: @household, user: @user, entry_id: @move.id, note: "")
    assert_nil @move.reload.note
    assert_equal "Uniform fund", @move.note_edits.sole.previous_note
  end

  test "refuses a spend, which is revised instead, and a note over 500 characters" do
    spend = spend!(@household, @groceries, 500)
    assert_raises(Ledger::Error) do
      Ledger::EditNote.call(household: @household, user: @user, entry_id: spend.id, note: "x")
    end
    assert_raises(Ledger::Error) do
      Ledger::EditNote.call(household: @household, user: @user, entry_id: @move.id, note: "x" * 501)
    end
  end

  test "only reaches entries of its own household" do
    other = create_household(name: "Other family")
    their_move = Ledger::MoveCash.call(household: other, user: owner_of(other),
      from_id: env(other, "Groceries").id, to_id: env(other, "Transport").id, amount_cents: 100)

    assert_raises(ActiveRecord::RecordNotFound) do
      Ledger::EditNote.call(household: @household, user: @user, entry_id: their_move.id, note: "Mine now")
    end
    assert_nil their_move.reload.note
  end
end
