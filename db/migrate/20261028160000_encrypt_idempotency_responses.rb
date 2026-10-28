# Security E-2 (runbook F-2): the stored API answer for an Idempotency-Key
# holds decrypted entry notes. It is now encrypted at rest, which needs a text
# column (the ciphertext is an opaque string, not a JSON document the
# database should parse), and it is tied to the household it came from, so
# deleting the household deletes it (ON DELETE CASCADE). Keys for writes
# outside a household (tokens, new households) keep household_id NULL and go
# with the hourly expiry purge (PurgeExpiredIdempotencyKeysJob).
#
# Existing rows stay as plaintext JSON text. IdempotencyKey still replays
# them, and `bin/rails idempotency:purge_and_encrypt APPLY=1` deletes the
# expired ones and encrypts the rest.
class EncryptIdempotencyResponses < ActiveRecord::Migration[8.1]
  def up
    change_column :idempotency_keys, :response_body, :text, using: "response_body::text"
    add_reference :idempotency_keys, :household, foreign_key: { on_delete: :cascade }, index: true
  end

  def down
    remove_reference :idempotency_keys, :household, foreign_key: true, index: true
    # Encrypted rows can't go back to readable JSON; drop the answers rather
    # than leave ciphertext the old code would replay as the response.
    execute "UPDATE idempotency_keys SET response_body = NULL WHERE response_body IS NOT NULL AND response_body::jsonb ? 'p'"
    change_column :idempotency_keys, :response_body, :jsonb, using: "response_body::jsonb"
  end
end
