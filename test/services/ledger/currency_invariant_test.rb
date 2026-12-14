require "test_helper"

# Multi-currency slice 2: every posting carries a currency, every entry nets to
# zero in each currency, and a posting to an envelope is in its currency. The
# model refuses first; the deferred triggers refuse again at commit.
class Ledger::CurrencyInvariantTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    @zig = @household.envelopes.create!(name: "ZiG notes", currency_code: "ZWG")
  end

  test "envelopes and funding sources default to the household's home currency" do
    assert_equal "USD", @groceries.currency_code
    assert_equal "USD", @household.funding_sources.first.currency_code
    assert_equal "ZWG", @zig.currency_code
    assert_equal "ZiG300.00", @zig.format_money(30_000)
    assert_equal "$12.00", @groceries.format_money(1_200)
  end

  test "postings written by the services carry the envelope's currency" do
    entry = cash_in!(@household, { @zig => 3_000 })
    assert_equal [ "ZWG" ], entry.postings.map(&:currency_code).uniq
    assert_equal "ZWG", entry.cash_in.currency_code
    spend = spend!(@household, @zig, 1_000)
    assert_equal [ "ZWG" ], spend.postings.map(&:currency_code).uniq
    assert_equal 2_000, @zig.reload.balance_cents
    assert_ledger_consistent @household
  end

  test "the model refuses an entry that balances overall but not in each currency" do
    entry = @household.entries.new(kind: "move", created_by: @user, occurred_at: Time.current)
    entry.postings.build(household: @household, account_type: "Envelope", account_id: @groceries.id.to_s, amount_cents: -100, currency_code: "USD")
    entry.postings.build(household: @household, account_type: "Envelope", account_id: @zig.id.to_s, amount_cents: 100, currency_code: "ZWG")
    assert_not entry.valid?
    assert_includes entry.errors[:postings], "must sum to zero"
  end

  test "the model refuses a posting in another currency than its envelope" do
    posting = @household.postings.new(account_type: "Envelope", account_id: @zig.id.to_s, amount_cents: 100, currency_code: "USD")
    assert_not posting.valid?
    assert_match "envelope's currency", posting.errors[:currency_code].first
  end

  test "the trigger rejects postings unbalanced per currency even when they sum to zero overall" do
    entry = cash_in!(@household, { @groceries => 1_000 })
    error = assert_raises(ActiveRecord::StatementInvalid) do
      Entry.transaction(requires_new: true) do
        Entry.connection.execute("SET CONSTRAINTS postings_balanced IMMEDIATE")
        now = Time.current
        Posting.insert_all!([
          { entry_id: entry.id, household_id: @household.id, account_type: "External", account_id: "expense",
            amount_cents: 500, currency_code: "USD", created_at: now, updated_at: now },
          { entry_id: entry.id, household_id: @household.id, account_type: "External", account_id: "expense",
            amount_cents: -500, currency_code: "ZWG", created_at: now, updated_at: now }
        ])
      end
    end
    assert_match "ledger imbalance: USD postings", error.message
    assert_ledger_consistent @household
  end

  test "the trigger accepts an entry balanced in each of two currencies" do
    entry = cash_in!(@household, { @groceries => 1_000 })
    Entry.transaction(requires_new: true) do
      Entry.connection.execute("SET CONSTRAINTS postings_balanced IMMEDIATE")
      now = Time.current
      Posting.insert_all!([ [ "USD", 100 ], [ "USD", -100 ], [ "ZWG", 3_000 ], [ "ZWG", -3_000 ] ].map do |code, cents|
        { entry_id: entry.id, household_id: @household.id, account_type: "External", account_id: "adjustment",
          amount_cents: cents, currency_code: code, created_at: now, updated_at: now }
      end)
    end
    assert_empty LedgerVerifyJob.new.unbalanced_entry_ids
  end

  test "the trigger rejects a posting in another currency than its envelope" do
    entry = cash_in!(@household, { @groceries => 1_000 })
    error = assert_raises(ActiveRecord::StatementInvalid) do
      Entry.transaction(requires_new: true) do
        Entry.connection.execute("SET CONSTRAINTS postings_envelope_currency IMMEDIATE")
        Posting.where(entry_id: entry.id, account_type: "Envelope").update_all(currency_code: "ZWG")
      end
    end
    assert_match "currency mismatch", error.message
  end

  test "a posting written without a currency takes its envelope's (old code during a deploy)" do
    entry = cash_in!(@household, { @zig => 1_000 })
    now = Time.current
    Posting.insert_all!([
      { entry_id: entry.id, household_id: @household.id, account_type: "Envelope", account_id: @zig.id.to_s, amount_cents: 5, created_at: now, updated_at: now },
      { entry_id: entry.id, household_id: @household.id, account_type: "External", account_id: "adjustment", amount_cents: -5, created_at: now, updated_at: now }
    ])
    codes = Posting.where(entry_id: entry.id).order(:id).last(2).map(&:currency_code)
    assert_equal [ "ZWG", "USD" ], codes
  end

  test "an envelope that has been used can't change currency" do
    cash_in!(@household, { @zig => 1_000 })
    assert_not @zig.update(currency_code: "USD")
    assert_match "can't change", @zig.errors[:currency_code].first

    error = assert_raises(ActiveRecord::StatementInvalid) do
      Envelope.transaction(requires_new: true) do
        Envelope.connection.execute("SET CONSTRAINTS envelopes_currency_change IMMEDIATE")
        Envelope.where(id: @zig.id).update_all(currency_code: "USD")
      end
    end
    assert_match "currency mismatch", error.message
  end

  test "an unused envelope can change currency, an unknown currency is refused" do
    assert @zig.update(currency_code: "ZAR")
    assert_not @zig.update(currency_code: "XYZ")
  end

  test "the verifier reports postings in another currency than their envelope" do
    entry = cash_in!(@household, { @groceries => 1_000 })
    posting = entry.postings.find_by(account_type: "Envelope")
    # Bypass the trigger, as a bad import would. DDL is transactional, so
    # the test's rollback switches it back on.
    Posting.connection.execute("SET CONSTRAINTS ALL IMMEDIATE")
    Posting.connection.execute("SET CONSTRAINTS ALL DEFERRED")
    Posting.connection.execute("ALTER TABLE postings DISABLE TRIGGER postings_envelope_currency")
    posting.update_columns(currency_code: "ZWG")
    assert_equal [ posting.id ], LedgerVerifyJob.new.mismatched_currency_posting_ids
    assert_includes LedgerVerifyJob.new.unbalanced_entry_ids, entry.id
  end

  test "the verifier finds nothing wrong after ordinary work in two currencies" do
    cash_in!(@household, { @groceries => 1_000 })
    cash_in!(@household, { @zig => 3_000 })
    spend!(@household, @zig, 500)
    assert_empty LedgerVerifyJob.perform_now
    assert_empty LedgerVerifyJob.new.unbalanced_entry_ids
    assert_empty LedgerVerifyJob.new.mismatched_currency_posting_ids
  end
end
