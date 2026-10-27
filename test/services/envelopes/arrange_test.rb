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

  # --- Groups (BRIEF R5, R7, R8; PR C) ----------------------------------------

  def arrange_groups(groups, ungrouped, household: @household)
    Envelopes::Arrange.call(household: household, groups: groups, ungrouped_ids: ungrouped)
  end

  def layout
    @household.envelope_groups.ordered.map { |g| [ g.name, g.envelopes.spendable.ordered.map(&:name) ] } +
      [ [ nil, @household.envelopes.spendable.where(envelope_group_id: nil).ordered.map(&:name) ] ]
  end

  test "one save carries the groups: group order, each group's envelopes, then the ungrouped" do
    bills, fun = @household.envelope_groups.create!(name: "Bills"), @household.envelope_groups.create!(name: "Fun")
    @groceries.update!(envelope_group: fun)

    result = arrange_groups([ { id: fun.id, envelope_ids: [ @airtime.id ] }, { id: bills.id, envelope_ids: [ @gas.id, @transport.id ] } ], [ @groceries.id ])

    assert_equal [ [ "Fun", [ "Airtime & data" ] ], [ "Bills", [ "Gas", "Transport" ] ], [ nil, [ "Groceries" ] ] ], layout
    assert_equal [ 1, 2 ], [ fun.reload.position, bills.reload.position ]
    # The flat order (other table styles) follows the groups, positions 1..n.
    assert_equal [ "Airtime & data", "Gas", "Transport", "Groceries" ], order
    assert_equal [ 1, 2, 3, 4 ], positions
    assert_equal [ "Airtime & data", "Gas", "Transport", "Groceries" ], result.map(&:name)
    assert_equal 1000, @piggy.reload.position
  end

  test "form-style groups (index-keyed hash, string ids, an empty group without envelope_ids) work" do
    bills, kids = @household.envelope_groups.create!(name: "Bills"), @household.envelope_groups.create!(name: "Kids")
    form = ActionController::Parameters.new(
      "0" => { "id" => kids.id.to_s }, "1" => { "id" => bills.id.to_s, "envelope_ids" => [ @gas.id.to_s ] }
    )
    arrange_groups(form, [ @groceries, @transport, @airtime ].map { it.id.to_s })
    assert_equal [ [ "Kids", [] ], [ "Bills", [ "Gas" ] ], [ nil, [ "Groceries", "Transport", "Airtime & data" ] ] ], layout
  end

  test "the flat order leaves groups alone" do
    bills = @household.envelope_groups.create!(name: "Bills")
    @gas.update!(envelope_group: bills)
    arrange([ @airtime.id, @gas.id, @transport.id, @groceries.id ])
    assert_equal bills.id, @gas.reload.envelope_group_id
  end

  test "archived envelopes keep their group and are left out of the arrangement" do
    bills = @household.envelope_groups.create!(name: "Bills")
    @gas.update!(envelope_group: bills)
    @gas.archive!
    arrange_groups([ { id: bills.id, envelope_ids: [ @transport.id ] } ], [ @groceries.id, @airtime.id ])
    assert_equal bills.id, @gas.reload.envelope_group_id
  end

  test "a group added or deleted meanwhile is stale and nothing is written" do
    bills = @household.envelope_groups.create!(name: "Bills")
    @gas.update!(envelope_group: bills)
    before = layout
    kids = @household.envelope_groups.create!(name: "Kids") # someone added one since the list was read
    error = assert_raises(Envelopes::Arrange::Stale) do
      arrange_groups([ { id: bills.id, envelope_ids: [ @transport.id ] } ], [ @gas.id, @groceries.id, @airtime.id ])
    end
    assert_equal [ bills.id, kids.id ], error.current_group_ids
    assert_equal @household.envelopes.spendable.ordered.ids, error.current_ids
    assert_equal before, layout - [ [ "Kids", [] ] ]

    # An envelope missing from the lists is stale too.
    assert_raises(Envelopes::Arrange::Stale) do
      arrange_groups([ { id: bills.id, envelope_ids: [ @gas.id ] }, { id: kids.id } ], [ @groceries.id, @airtime.id ])
    end
    assert_equal bills.id, @gas.reload.envelope_group_id
    assert_nil @transport.reload.envelope_group_id
  end

  test "another household's group or envelope is refused and nothing is written anywhere" do
    bills = @household.envelope_groups.create!(name: "Bills")
    theirs = create_household(name: "Theirs")
    their_group = theirs.envelope_groups.create!(name: "Bills")
    all = [ @groceries, @transport, @gas, @airtime ].map(&:id)

    error = assert_raises(Envelopes::Arrange::Invalid) do
      arrange_groups([ { id: bills.id, envelope_ids: [] }, { id: their_group.id, envelope_ids: [ @gas.id ] } ], all - [ @gas.id ])
    end
    assert_match(/No such group: #{their_group.id}/, error.message)
    assert_raises(Envelopes::Arrange::Invalid) do
      arrange_groups([ { id: bills.id, envelope_ids: [ env(theirs, "Gas").id ] } ], all)
    end
    assert_nil @gas.reload.envelope_group_id
    assert_equal [], their_group.envelopes.to_a
    assert_equal 1, bills.reload.position
  end

  test "malformed arrangements are refused" do
    bills = @household.envelope_groups.create!(name: "Bills")
    all = [ @groceries, @transport, @gas, @airtime ].map(&:id)
    [
      [ "bills", all ],                                                                # not a list
      [ [ bills.id ], all ],                                                           # not {id, envelope_ids}
      [ [ { envelope_ids: [] } ], all ],                                               # no id
      [ [ { id: bills.id }, { id: bills.id } ], all ],                                 # same group twice
      [ [ { id: bills.id, envelope_ids: [ @gas.id ] } ], all ],                        # same envelope twice
      [ [ { id: bills.id, envelope_ids: [ @piggy.id ] } ], all ],                      # the piggy
      [ [ { id: bills.id, envelope_ids: "gas" } ], all ],                              # ids not a list
      [ [ { id: bills.id } ], "all" ]                                                  # ungrouped not a list
    ].each do |groups, ungrouped|
      assert_raises(Envelopes::Arrange::Invalid, groups.inspect) { arrange_groups(groups, ungrouped) }
    end
    assert_nil @piggy.reload.envelope_group_id
  end

  test "a grouped save is one transaction and one refresh" do
    bills, kids = @household.envelope_groups.create!(name: "Bills"), @household.envelope_groups.create!(name: "Kids")
    statements = []
    callback = ->(*, payload) { statements << payload[:sql] }
    broadcasts = capture_turbo_stream_broadcasts([ @household, :ledger ]) do
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
        arrange_groups([ { id: kids.id, envelope_ids: [ @gas.id ] }, { id: bills.id, envelope_ids: [ @transport.id, @groceries.id ] } ], [ @airtime.id ])
      end
    end
    assert_equal [ "refresh" ], broadcasts.map { it["action"] }
    assert_equal 1, statements.count { |s| s.match?(/\A(BEGIN|SAVEPOINT)/) }
    opened = statements.index { |s| s.match?(/\A(BEGIN|SAVEPOINT)/) }
    closed = statements.rindex { |s| s.match?(/\A(COMMIT|RELEASE SAVEPOINT)/) }
    writes = statements.each_index.select { |i| statements[i].match?(/\AUPDATE "(envelopes|envelope_groups)"/) }
    assert writes.size >= 5
    assert writes.all? { |i| i > opened && i < closed }, "writes escaped the transaction"
  end
end
