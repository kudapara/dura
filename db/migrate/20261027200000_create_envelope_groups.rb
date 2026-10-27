# Envelope groups (BRIEF R5, R7, R8): named sections of a household's table
# (Bills, Kids, Fun). Groups belong to the household, like the envelope order,
# so everyone sees the same grouping. An envelope is in at most one group.
#
# One composite FK does both jobs: (household_id, envelope_group_id) must be a
# group of the SAME household (an envelope can't point at another household's
# group), and deleting a group sets only envelope_group_id to NULL, so its
# envelopes become ungrouped and are otherwise untouched. The column list in
# ON DELETE SET NULL (envelope_group_id) needs PostgreSQL 15+ (prod: 16).
# Ungrouped rows (NULL) are ignored by the FK under MATCH SIMPLE.
class CreateEnvelopeGroups < ActiveRecord::Migration[8.1]
  def change
    create_table :envelope_groups do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :name, null: false
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :envelope_groups, "household_id, lower((name)::text)", unique: true, name: "index_envelope_groups_unique_name"
    add_index :envelope_groups, %i[household_id id], unique: true, name: "index_envelope_groups_household_id_id"
    add_check_constraint :envelope_groups, "char_length(name) BETWEEN 1 AND 30", name: "envelope_groups_name_length"

    add_column :envelopes, :envelope_group_id, :bigint
    add_index :envelopes, :envelope_group_id
    reversible do |dir|
      dir.up do
        execute <<~SQL
          ALTER TABLE envelopes ADD CONSTRAINT envelopes_envelope_group_fk
            FOREIGN KEY (household_id, envelope_group_id) REFERENCES envelope_groups (household_id, id)
            ON DELETE SET NULL (envelope_group_id)
        SQL
      end
      dir.down { execute "ALTER TABLE envelopes DROP CONSTRAINT envelopes_envelope_group_fk" }
    end
  end
end
