# API access for apps, scripts and AI agents (docs/api.md).
#
# Tokens are sessions: a token session has a token_digest (SHA-256 of the
# bearer token; the token itself is never stored) and a name ("Hermes agent").
# They show on the account screen next to signed-in devices and are revoked
# the same way.
#
# idempotency_keys lets clients retry a write safely: the first response for a
# key is stored and replayed for 24 hours.
class AddApiAccess < ActiveRecord::Migration[8.1]
  def change
    add_column :sessions, :token_digest, :string
    add_column :sessions, :name, :string
    add_column :sessions, :last_used_at, :datetime
    add_index :sessions, :token_digest, unique: true, where: "token_digest IS NOT NULL"

    create_table :idempotency_keys do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.string :key, null: false
      t.string :fingerprint, null: false
      t.integer :response_status
      t.jsonb :response_body
      t.timestamps
    end
    add_index :idempotency_keys, %i[user_id key], unique: true
    add_index :idempotency_keys, :created_at
  end
end
