# Deletes Idempotency-Key rows past their TTL (security E-2). Expired keys
# can't be replayed anyway; without this their stored answers (entry notes
# included) would sit in the table until the same user reused the same key.
# Runs hourly from config/recurring.yml.
class PurgeExpiredIdempotencyKeysJob < ApplicationJob
  queue_as :default

  def perform
    deleted = IdempotencyKey.expired.in_batches(of: 1_000).delete_all
    Rails.logger.info({ event: "idempotency_keys.purged", deleted: deleted }.to_json)
    deleted
  end
end
