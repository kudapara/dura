# Envelope IOU forgiveness (docs/brainstorms/2026-12-03-envelope-iou-forgiveness-requirements.md).
#
# A write-off cancels what one envelope owes another without moving cash: the
# creditor's notes were already spent, so the loss stays there and nothing is
# paid twice. It is a memo entry (kind "write_off", no postings) and this table
# holds the pair and the amount, the way spends holds a spend's. The IOU math
# stays derived: Ious::Calculator subtracts write-offs like settles.
class CreateWriteOffs < ActiveRecord::Migration[8.1]
  KINDS_BEFORE = "kind IN ('cash_in', 'spend', 'move', 'settle', 'adjustment', 'loan')".freeze
  KINDS_AFTER = "kind IN ('cash_in', 'spend', 'move', 'settle', 'adjustment', 'loan', 'write_off')".freeze

  def up
    create_table :write_offs do |t|
      t.references :entry, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :debtor_envelope, null: false, foreign_key: { to_table: :envelopes }
      t.references :creditor_envelope, null: false, foreign_key: { to_table: :envelopes }
      t.bigint :amount_cents, null: false
      t.timestamps
    end
    add_check_constraint :write_offs, "amount_cents > 0", name: "write_offs_positive"
    add_check_constraint :write_offs, "debtor_envelope_id <> creditor_envelope_id", name: "write_offs_two_envelopes"

    remove_check_constraint :entries, name: "entries_kind"
    add_check_constraint :entries, KINDS_AFTER, name: "entries_kind"
  end

  def down
    remove_check_constraint :entries, name: "entries_kind"
    add_check_constraint :entries, KINDS_BEFORE, name: "entries_kind"
    drop_table :write_offs
  end
end
