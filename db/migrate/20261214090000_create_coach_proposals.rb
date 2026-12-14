# Changes the money coach drafts for a person to confirm (PRD §8.7). The
# model never writes: it fills in a typed payload (`lines`, one or more
# registered proposal types, encrypted like entry notes because it can hold a
# note), and only the asker's Confirm runs the normal services, once.
#
# coach_messages.blocks holds the rich answer blocks (figure, breakdown, ...)
# the server built from its own tool results for that reply.
class CreateCoachProposals < ActiveRecord::Migration[8.1]
  def change
    create_table :coach_proposals do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.references :coach_message, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.string :status, null: false, default: "pending"
      t.text :lines, null: false
      t.jsonb :results, null: false, default: []
      t.string :error
      t.datetime :expires_at, null: false
      t.datetime :decided_at
      t.timestamps
      t.check_constraint "status IN ('pending', 'confirmed', 'dismissed', 'expired', 'failed')", name: "coach_proposals_status"
    end
    add_index :coach_proposals, %i[household_id user_id status]

    add_column :coach_messages, :blocks, :jsonb, null: false, default: []
  end
end
