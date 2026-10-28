# One-off cleanup for security E-2, run once after the deploy. Dry run by
# default: it only counts. APPLY=1 deletes expired Idempotency-Key rows and
# encrypts the live ones still stored as plaintext from before E-2.
#
#   bin/rails idempotency:purge_and_encrypt            # dry run: counts only
#   bin/rails idempotency:purge_and_encrypt APPLY=1    # purge + encrypt
#
# Safe to re-run: a second APPLY run finds nothing to do.
namespace :idempotency do
  desc "Delete expired Idempotency-Key rows and encrypt live plaintext ones (dry run unless APPLY=1)"
  task purge_and_encrypt: :environment do
    apply = ENV["APPLY"] == "1"
    expired = IdempotencyKey.expired
    live = IdempotencyKey.where.not(id: expired.select(:id)).where.not(response_body: nil)
    legacy = live.select(:id, :response_body).find_each.select(&:legacy_plaintext?)

    puts "#{apply ? "APPLYING" : "DRY RUN"}: #{expired.count} expired row(s) to delete, " \
         "#{legacy.size} live plaintext row(s) to encrypt, #{IdempotencyKey.count} row(s) in total"
    next unless apply

    # One transaction: a failure (e.g. missing encryption keys) changes nothing.
    deleted = encrypted = 0
    IdempotencyKey.transaction do
      encrypted = legacy.count { |row| IdempotencyKey.find_by(id: row.id)&.encrypt_legacy_response! }
      deleted = expired.delete_all
    end
    puts "deleted #{deleted}, encrypted #{encrypted}, #{IdempotencyKey.count} row(s) left"
  end
end
