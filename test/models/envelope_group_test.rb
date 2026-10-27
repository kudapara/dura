require "test_helper"
require "turbo/broadcastable/test_helper"

# Envelope groups (BRIEF R5, R7, R8): household-owned named sections. Deleting
# a group ungroups its envelopes and never archives or deletes them; a group
# can only hold its own household's envelopes, never the piggy.
class EnvelopeGroupTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  setup do
    @household = create_household(name: "Kitchen")
    @groceries, @transport, @gas, @airtime = LedgerTestHelper::PRESETS.map { |n| env(@household, n) }
    @piggy = @household.envelopes.find_by!(kind: "piggy")
  end

  def group(name, household: @household) = household.envelope_groups.create!(name: name)

  test "name is 1-30 characters, unique per household whatever the case" do
    bills = group("  Bills  ")
    assert_equal "Bills", bills.name
    assert_not @household.envelope_groups.new(name: "").valid?
    assert_not @household.envelope_groups.new(name: "x" * 31).valid?
    assert @household.envelope_groups.new(name: "x" * 30).valid?

    dupe = @household.envelope_groups.new(name: "BILLS")
    assert_not dupe.valid?
    assert_includes dupe.errors[:name], "is already a group"
    # The DB says so too, if two requests race past the validation.
    assert_raises(ActiveRecord::RecordNotUnique) do
      EnvelopeGroup.transaction(requires_new: true) { dupe.save!(validate: false) }
    end

    # Another household may use the same name.
    assert group("Bills", household: create_household(name: "Theirs")).persisted?
  end

  test "new groups go last" do
    assert_equal [ 1, 2, 3 ], [ group("Bills"), group("Kids"), group("Fun") ].map(&:position)
    assert_equal %w[Bills Kids Fun], @household.envelope_groups.ordered.map(&:name)
  end

  test "deleting a group ungroups its envelopes: none deleted, none archived" do
    bills = group("Bills")
    [ @groceries, @gas ].each { it.update!(envelope_group: bills) }
    @gas.archive! # archiving keeps the group...
    assert_equal bills.id, @gas.reload.envelope_group_id
    count, archived = @household.envelopes.count, @household.envelopes.where.not(archived_at: nil).ids

    bills.destroy!

    assert_equal count, @household.envelopes.count
    assert_equal archived, @household.envelopes.where.not(archived_at: nil).ids
    assert_nil @groceries.reload.envelope_group_id
    assert_nil @gas.reload.envelope_group_id # ...and deleting it ungroups archived ones too
    assert_nil @groceries.archived_at
  end

  test "the database ungroups too when a group row is deleted directly" do
    bills = group("Bills")
    @groceries.update!(envelope_group: bills)
    EnvelopeGroup.where(id: bills.id).delete_all
    assert_nil @groceries.reload.envelope_group_id
    assert @groceries.reload.persisted?
  end

  test "an envelope can't join another household's group, in the model or the database" do
    theirs = group("Bills", household: create_household(name: "Theirs"))
    @groceries.envelope_group = theirs
    assert_not @groceries.valid?
    assert_includes @groceries.errors[:envelope_group], "must be one of this household's groups"

    assert_raises(ActiveRecord::InvalidForeignKey) do
      Envelope.transaction(requires_new: true) { @groceries.update_columns(envelope_group_id: theirs.id) }
    end
    assert_nil @groceries.reload.envelope_group_id
  end

  test "the piggy bank is never in a group" do
    @piggy.envelope_group = group("Savings")
    assert_not @piggy.valid?
    assert_includes @piggy.errors[:envelope_group], "can't hold the piggy bank"
  end

  test "creating, renaming, deleting a group and moving an envelope refresh everyone's table" do
    bills = nil
    assert_equal [ "refresh" ], capture_turbo_stream_broadcasts([ @household, :ledger ]) { bills = group("Bills") }.map { it["action"] }
    assert_turbo_stream_broadcasts([ @household, :ledger ], count: 1) { @groceries.update!(envelope_group: bills) }
    assert_turbo_stream_broadcasts([ @household, :ledger ], count: 1) { bills.update!(name: "Monthly bills") }
    assert_empty capture_turbo_stream_broadcasts([ @household, :ledger ]) { @groceries.update!(name: "Food") }
    assert_turbo_stream_broadcasts([ @household, :ledger ], count: 1) { bills.destroy! }
  end
end
