require "test_helper"
require Rails.root.join("db/migrate/20261214130000_add_currencies_to_the_ledger")

# The production migration, run for real: roll it back inside the test
# transaction (Postgres DDL is transactional), write rows the way the old
# release did, migrate up again and check the backfill. The test transaction
# rolls everything back afterwards.
class AddCurrenciesToTheLedgerTest < ActiveSupport::TestCase
  setup do
    @usd = create_household(name: "Dollar family")
    @zig = create_household(name: "ZiG family")
    @odd = create_household(name: "Custom family")
    cash_in!(@usd, { env(@usd, "Groceries") => 1_000 })
    cash_in!(@zig, { env(@zig, "Groceries") => 3_000 })
    spend!(@zig, env(@zig, "Groceries"), 500)
    # Run the deferred ledger checks now: Postgres won't ALTER a table with
    # trigger events still pending (a real migration starts with none).
    ActiveRecord::Base.connection.execute("SET CONSTRAINTS ALL IMMEDIATE")
  end

  teardown do
    [ Envelope, Posting, FundingSource, CashIn, Household ].each(&:reset_column_information)
  end

  test "aligns each household's code to its symbol and backfills every row" do
    migration = AddCurrenciesToTheLedger.new
    migration.verbose = false
    migration.down

    # Before currencies: the symbol was all people saw, the code stayed USD.
    sql = ActiveRecord::Base.connection
    sql.execute("UPDATE households SET currency_symbol = 'ZiG', currency_code = 'USD' WHERE id = #{@zig.id}")
    sql.execute("UPDATE households SET currency_symbol = 'US$', currency_code = 'USD' WHERE id = #{@odd.id}")

    migration.up

    assert_equal "USD", @usd.reload.currency_code
    assert_equal "$", @usd.currency_symbol
    assert_equal "ZWG", @zig.reload.currency_code
    assert_equal "ZiG", @zig.currency_symbol, "the symbol people see never changes"
    assert_equal "USD", @odd.reload.currency_code, "an unknown symbol leaves the code alone"

    { @usd => "USD", @zig => "ZWG", @odd => "USD" }.each do |household, code|
      assert_equal [ code ], household.envelopes.distinct.pluck(:currency_code), household.name
      assert_equal [ code ], household.funding_sources.distinct.pluck(:currency_code), household.name
      assert_equal [ code ], household.postings.distinct.pluck(:currency_code), household.name if household.postings.any?
      household.cash_ins.each do |c|
        assert_equal [ code, code ], [ c.currency_code, c.electronic_currency_code ]
      end
    end

    # Every existing entry still balances, and balances are untouched.
    assert_empty LedgerVerifyJob.new.unbalanced_entry_ids
    assert_empty LedgerVerifyJob.new.mismatched_currency_posting_ids
    assert_equal 2_500, env(@zig, "Groceries").balance_cents
    assert_equal "ZiG25.00", @zig.format_money(2_500), "a ZiG household reads in its own symbol, as before"
  end

  test "rolls back cleanly to the single-sum ledger" do
    migration = AddCurrenciesToTheLedger.new
    migration.verbose = false
    migration.down
    assert_not ActiveRecord::Base.connection.column_exists?(:postings, :currency_code)
    assert_not ActiveRecord::Base.connection.column_exists?(:envelopes, :currency_code)
    body = ActiveRecord::Base.connection.select_value("SELECT prosrc FROM pg_proc WHERE proname = 'check_entry_balanced'")
    assert_no_match "currency_code", body
    migration.up
    assert ActiveRecord::Base.connection.column_exists?(:postings, :currency_code)
  end
end
