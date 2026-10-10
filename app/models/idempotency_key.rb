# One API write, remembered so a retry with the same Idempotency-Key replays
# the first answer instead of recording the spend twice. Keys are per user and
# live for TTL; an older key is treated as unused.
class IdempotencyKey < ApplicationRecord
  TTL = 24.hours

  belongs_to :user

  validates :key, presence: true, length: { maximum: 255 }

  scope :expired, -> { where(created_at: ...TTL.ago) }

  def expired? = created_at < TTL.ago
  def finished? = response_status.present?
end
