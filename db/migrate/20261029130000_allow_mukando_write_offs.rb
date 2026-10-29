# M19 (tmp/BRIEF.md): a "write-off" of what a member still owes at share-out.
# The keeper records it, every other active member confirms it, and it moves
# no money: like a reversal it names no location, but it names the member.
class AllowMukandoWriteOffs < ActiveRecord::Migration[8.1]
  KINDS_BEFORE = "kind IN ('contribution', 'payout', 'loan_out', 'loan_repayment', 'handover', 'share_out', 'reversal')".freeze
  KINDS_AFTER = "kind IN ('contribution', 'payout', 'loan_out', 'loan_repayment', 'handover', 'share_out', 'reversal', 'write_off')".freeze

  LOCATIONS_BEFORE = <<~SQL.squish.freeze
    (kind IN ('contribution', 'loan_repayment') AND to_location_id IS NOT NULL AND from_location_id IS NULL)
    OR (kind IN ('payout', 'loan_out', 'share_out') AND from_location_id IS NOT NULL AND to_location_id IS NULL)
    OR (kind = 'handover' AND from_location_id IS NOT NULL AND to_location_id IS NOT NULL AND from_location_id <> to_location_id)
    OR (kind = 'reversal' AND from_location_id IS NULL AND to_location_id IS NULL AND reverses_id IS NOT NULL)
  SQL
  LOCATIONS_AFTER = <<~SQL.squish.freeze
    #{LOCATIONS_BEFORE}
    OR (kind = 'write_off' AND from_location_id IS NULL AND to_location_id IS NULL AND reverses_id IS NULL AND member_id IS NOT NULL)
  SQL

  def up
    swap(KINDS_AFTER, LOCATIONS_AFTER)
  end

  def down
    execute "DELETE FROM mukando_confirmations WHERE entry_id IN (SELECT id FROM mukando_entries WHERE kind = 'write_off' OR reverses_id IN (SELECT id FROM mukando_entries WHERE kind = 'write_off'))"
    execute "DELETE FROM mukando_entries WHERE reverses_id IN (SELECT id FROM mukando_entries WHERE kind = 'write_off')"
    execute "DELETE FROM mukando_entries WHERE kind = 'write_off'"
    swap(KINDS_BEFORE, LOCATIONS_BEFORE)
  end

  private
    def swap(kinds, locations)
      remove_check_constraint :mukando_entries, name: "mukando_entries_kind"
      remove_check_constraint :mukando_entries, name: "mukando_entries_locations"
      add_check_constraint :mukando_entries, kinds, name: "mukando_entries_kind"
      add_check_constraint :mukando_entries, locations, name: "mukando_entries_locations"
    end
end
