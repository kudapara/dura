require "test_helper"

# The ledger's last lines of defence: the database refuses unbalanced entries,
# concurrent writers can't lose updates, and the nightly verifier catches drift.
class Ledger::IntegrityTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @groceries = env(@household, "Groceries")
  end

  test "the deferred trigger rejects an unbalanced entry even when the model is bypassed" do
    entry = cash_in!(@household, { @groceries => 1_000 })

    # The trigger is DEFERRABLE INITIALLY DEFERRED and would fire at commit;
    # the test transaction never commits, so make it fire right away.
    error = assert_raises(ActiveRecord::StatementInvalid) do
      Entry.transaction(requires_new: true) do
        Entry.connection.execute("SET CONSTRAINTS postings_balanced IMMEDIATE")
        Posting.insert_all!([ { entry_id: entry.id, household_id: @household.id, account_type: "Envelope",
          account_id: @groceries.id.to_s, amount_cents: 500, created_at: Time.current, updated_at: Time.current } ])
      end
    end
    assert_match "ledger imbalance", error.message
    assert_ledger_consistent @household
  end

  test "the model refuses postings that don't sum to zero" do
    entry = @household.entries.new(kind: "move", created_by: owner_of(@household), occurred_at: Time.current)
    entry.postings.build(household: @household, account_type: "Envelope", account_id: @groceries.id.to_s, amount_cents: 100)
    assert_not entry.valid?
    assert_includes entry.errors[:postings], "must sum to zero"
  end

  test "random sequences of operations keep every invariant" do
    user = owner_of(@household)
    envs = @household.envelopes.spendable.to_a
    rng = Random.new(42)
    cash_in!(@household, envs.to_h { [ it, 10_000 ] })
    entries = []

    60.times do
      a, b = envs.sample(2, random: rng)
      amount = rng.rand(1..3_000)
      begin
        entries << case rng.rand(5)
        when 0 then spend!(@household, a, amount, cash: b)
        when 1 then spend!(@household, a, amount)
        when 2 then Ledger::MoveCash.call(household: @household, user: user, from_id: a.id, to_id: b.id, amount_cents: amount)
        when 3
          iou = Ious::Calculator.new(@household).call.first
          iou && Ledger::Settle.call(household: @household, user: user, debtor_id: iou.debtor_id, creditor_id: iou.creditor_id)
        when 4
          victim = entries.compact.select(&:reversible?).sample(random: rng)
          victim && Ledger::Reverse.call(household: @household, user: user, entry_id: victim.reload.id)
        end
      rescue Ledger::Error
        nil
      end
    end

    assert_ledger_consistent @household
    assert_empty LedgerVerifyJob.perform_now
    total = @household.envelopes.sum(:balance_cents)
    external = @household.postings.where(account_type: "External").sum(:amount_cents)
    assert_equal 0, total + external
  end

  test "the verifier reports and repairs drift" do
    cash_in!(@household, { @groceries => 1_000 })
    @groceries.update_columns(balance_cents: 999)

    drifts = LedgerVerifyJob.perform_now
    assert_equal [ [ @groceries.id, 999, 1_000 ] ], drifts.map { [ it.envelope_id, it.cached_cents, it.computed_cents ] }

    LedgerVerifyJob.perform_now(repair: true)
    assert_equal 1_000, @groceries.reload.balance_cents
    assert_empty LedgerVerifyJob.perform_now
  end
end

# Real threads need real commits, so this test doesn't use a wrapping transaction.
class Ledger::ConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  teardown do
    Household.where(name: "Concurrency").find_each do |h|
      ids = h.users.pluck(:id)
      Household.where(id: h.id).delete_all
      User.where(id: ids).delete_all
    end
  end

  test "two partners spending at the same moment never lose an update" do
    household = create_household(name: "Concurrency")
    groceries = env(household, "Groceries")
    partner = create_user("Rudo")
    household.memberships.create!(user: partner, role: "member")
    cash_in!(household, { groceries => 50_000 })

    users = [ owner_of(household), partner ]
    # Stay under the connection pool size (RAILS_MAX_THREADS, default 5).
    threads = 4.times.map do |i|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          spend!(household, groceries, 1_000, user: users[i % 2])
        end
      end
    end
    threads.each(&:join)

    assert_equal 46_000, groceries.reload.balance_cents
    assert_ledger_consistent household
  end
end
