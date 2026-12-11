# Note-only edits of entries (moves, settles, write-offs).
#
# Entries are immutable: a spend edit reverses the entry and records a new one,
# so the old row stays as the audit trail. A note edit changes no money, so
# reversing would be wrong, but silently overwriting the note would lose what it
# said. This table is the append-only trail instead: one row per change, with
# who made it, when, and the note it replaced (encrypted like entries.note).
class CreateEntryNoteEdits < ActiveRecord::Migration[8.1]
  def change
    create_table :entry_note_edits do |t|
      t.references :entry, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: { to_table: :users }
      t.text :previous_note
      t.datetime :created_at, null: false
    end
    add_index :entry_note_edits, [ :entry_id, :created_at ]
  end
end
