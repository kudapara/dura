# One API write, remembered so a retry with the same Idempotency-Key replays
# the first answer instead of recording the spend twice. Keys are per user and
# live for TTL; an older key is treated as unused and PurgeExpiredIdempotencyKeysJob
# deletes it within the hour.
#
# The stored answer is the full API response, decrypted entry notes included,
# so it is encrypted at rest like Entry#note (security E-2). Keys for a
# household's endpoints carry household_id and are deleted with the household.
class IdempotencyKey < ApplicationRecord
  TTL = 24.hours

  belongs_to :user
  belongs_to :household, optional: true

  serialize :response_body, coder: JSON
  encrypts :response_body

  validates :key, presence: true, length: { maximum: 255 }

  scope :expired, -> { where(created_at: ...TTL.ago) }

  def expired? = created_at < TTL.ago
  def finished? = response_status.present?

  # Rows written before E-2 hold plaintext JSON. They are readable until
  # `idempotency:purge_and_encrypt` encrypts them (or they expire).
  def legacy_plaintext?
    raw = read_attribute_before_type_cast(:response_body)
    raw.present? && !ActiveRecord::Encryption.encryptor.encrypted?(raw)
  end

  # The stored answer, whether the row is encrypted or still legacy plaintext.
  def replay_body
    legacy_plaintext? ? JSON.parse(read_attribute_before_type_cast(:response_body)) : response_body
  end

  # Encrypts a legacy row in place without reading the old value through the
  # encrypted attribute (which would fail to decrypt it). Returns false when
  # there was nothing to do.
  def encrypt_legacy_response!
    return false unless legacy_plaintext?
    ciphertext = self.class.type_for_attribute(:response_body).serialize(JSON.parse(read_attribute_before_type_cast(:response_body)))
    # Array form: a hash would cast (and encrypt) the ciphertext a second time.
    self.class.where(id: id).update_all([ "response_body = ?", ciphertext ])
    true
  end
end
