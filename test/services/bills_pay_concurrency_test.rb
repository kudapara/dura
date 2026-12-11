require "test_helper"

# The remaining amount on a due date is checked under a row lock, so two
# payments that arrive at the same moment cannot both spend the last of it.
# This test needs real concurrent connections, so it does not run inside the
# usual test transaction (each thread must see the other's commit).
class BillsPayConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @household = create_household(name: "Race family")
    @kuda = owner_of(@household)
    @envelope = env(@household, "Groceries")
    cash_in!(@household, { @envelope => 100_000 })
    @bill = @household.bills.create!(name: "Rent", amount_cents: 30_000, due_on: Date.new(2026, 12, 5),
      repeat: "monthly", envelope: @envelope, created_by: @kuda)
    Bills::Occurrences.ensure_for(@household, from: Date.new(2026, 12, 5), to: Date.new(2026, 12, 5))
    @occurrence = @bill.occurrences.find_by!(due_on: Date.new(2026, 12, 5))
  end

  teardown do
    @household&.destroy!
    @kuda&.destroy!
  end

  test "two payments at once cannot overpay one due date" do
    ready = Queue.new
    go = Queue.new

    threads = 2.times.map do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          ready << :ready
          go.pop
          begin
            Bills::Pay.call(household: @household, user: @kuda, occurrence_id: @occurrence.id)
            :paid
          rescue Ledger::Error
            :refused
          end
        end
      end
    end

    2.times { ready.pop }
    2.times { go << :go }
    outcomes = threads.map(&:value)

    assert_equal 1, outcomes.count(:paid)
    assert_equal 1, outcomes.count(:refused)
    assert_equal 30_000, @occurrence.reload.paid_cents
    assert_equal 0, @occurrence.remaining_cents
  end
end
