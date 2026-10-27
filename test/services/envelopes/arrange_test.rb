require "test_helper"
require "turbo/broadcastable/test_helper"

# Envelopes::Arrange (BRIEF R10/R11): the one write path for envelope order.
class Envelopes::ArrangeTest < ActiveSupport::TestCase
  # Turbo adds this to every TestCase only once Action Cable has loaded, which
  # a run of this file alone may not have done yet.
  include Turbo::Broadcastable::TestHelper

  setup do
    @household = create_household(name: "Kitchen")
    @groceries, @transport, @gas, @airtime = LedgerTestHelper::PRESETS.map { |n| env(@household, n) }
    @piggy = @household.envelopes.find_by!(kind: "piggy")
  end

  def arrange(ids, household: @household)
    Envelopes::Arrange.call(household: household, envelope_ids: ids)
  end

  def order = @household.envelopes.spendable.ordered.map(&:name)
  def positions = @household.envelopes.spendable.ordered.map(&:position)

  test "rewrites positions 1..n in the given order and returns the envelopes in that order" do
    @household.envelopes.spendable.update_all(position: 40) # gaps and ties from old data
    result = arrange([ @airtime.id, @groceries.id, @gas.id, @transport.id ])
    assert_equal [ "Airtime & data", "Groceries", "Gas", "Transport" ], result.map(&:name)
    assert_equal [ "Airtime & data", "Groceries", "Gas", "Transport" ], order
    assert_equal [ 1, 2, 3, 4 ], positions
  end

  test "ids may arrive as strings (web form params)" do
    arrange([ @gas, @airtime, @groceries, @transport ].map { |e| e.id.to_s })
    assert_equal [ "Gas", "Airtime & data", "Groceries", "Transport" ], order
  end

  test "the piggy bank is untouched and can't be put in the order" do
    arrange([ @transport.id, @groceries.id, @gas.id, @airtime.id ])
    assert_equal 1000, @piggy.reload.position

    error = assert_raises(Envelopes::Arrange::Invalid) { arrange([ @piggy.id, @transport.id, @groceries.id, @gas.id, @airtime.id ]) }
    assert_match(/piggy/, error.message)
    assert_equal 1000, @piggy.reload.position
  end

  test "a stale set is refused and nothing is written" do
    before = positions
    # Someone added an envelope since the list was read.
    pharmacy = @household.envelopes.create!(name: "Pharmacy", color: Envelope::COLORS.first)
    error = assert_raises(Envelopes::Arrange::Stale) { arrange([ @airtime.id, @gas.id, @transport.id, @groceries.id ]) }
    assert_equal "The envelopes changed. Here's the latest.", error.message
    assert_equal @household.envelopes.spendable.ordered.ids, error.current_ids
    assert_includes error.current_ids, pharmacy.id
    assert_equal before + [ pharmacy.position ], positions

    # Someone archived one since the list was read.
    pharmacy.archive!
    assert_raises(Envelopes::Arrange::Stale) { arrange([ pharmacy.id, @airtime.id, @gas.id, @transport.id, @groceries.id ]) }
    # A missing one is stale too.
    assert_raises(Envelopes::Arrange::Stale) { arrange([ @airtime.id, @gas.id, @transport.id ]) }
    assert_equal before, positions
  end

  test "another household's ids are refused and nothing is written anywhere" do
    theirs = create_household(name: "Theirs")
    their_groceries = env(theirs, "Groceries")
    mine_before, theirs_before = positions, theirs.envelopes.ordered.pluck(:position)

    error = assert_raises(Envelopes::Arrange::Invalid) do
      arrange([ their_groceries.id, @airtime.id, @gas.id, @transport.id, @groceries.id ])
    end
    assert_match(/No such envelope: #{their_groceries.id}/, error.message)
    # Their full list, submitted against my household.
    assert_raises(Envelopes::Arrange::Invalid) { arrange(theirs.envelopes.spendable.ordered.ids.reverse) }
    assert_equal mine_before, positions
    assert_equal theirs_before, theirs.envelopes.ordered.pluck(:position)
  end

  test "malformed lists are refused" do
    ids = [ @groceries.id, @transport.id, @gas.id, @airtime.id ]
    assert_raises(Envelopes::Arrange::Invalid) { arrange(nil) }
    assert_raises(Envelopes::Arrange::Invalid) { arrange(ids.first.to_s) }
    assert_raises(Envelopes::Arrange::Invalid) { arrange(ids + [ ids.first ]) }
    assert_raises(Envelopes::Arrange::Invalid) { arrange(ids.first(3) + [ "four" ]) }
  end

  test "all position writes happen inside one transaction" do
    statements = []
    callback = ->(*, payload) { statements << payload[:sql] }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      arrange([ @airtime.id, @gas.id, @transport.id, @groceries.id ])
    end
    opened = statements.index { |s| s.match?(/\A(BEGIN|SAVEPOINT)/) }
    closed = statements.rindex { |s| s.match?(/\A(COMMIT|RELEASE SAVEPOINT)/) }
    updates = statements.each_index.select { |i| statements[i].match?(/\AUPDATE "envelopes"/) }
    assert_equal 4, updates.size
    assert updates.all? { |i| i > opened && i < closed }, "position updates escaped the transaction"
    assert_equal 1, statements.count { |s| s.match?(/\A(BEGIN|SAVEPOINT)/) }
  end

  test "members' open tables get a Turbo page refresh, not rendered HTML" do
    broadcasts = capture_turbo_stream_broadcasts([ @household, :ledger ]) do
      arrange([ @airtime.id, @gas.id, @transport.id, @groceries.id ])
    end
    assert_equal [ "refresh" ], broadcasts.map { |b| b["action"] }
  end

  test "a refused list broadcasts nothing" do
    assert_no_turbo_stream_broadcasts([ @household, :ledger ]) do
      assert_raises(Envelopes::Arrange::Stale) { arrange([ @airtime.id ]) }
    end
  end
end
