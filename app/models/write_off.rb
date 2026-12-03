# What one envelope forgave another (requirements: docs/brainstorms/
# 2026-12-03-envelope-iou-forgiveness-requirements.md). It cancels an IOU and
# moves no money: the creditor's notes were spent when the debt was made, so
# the loss already sits in its balance. The entry carries no postings.
class WriteOff < ApplicationRecord
  belongs_to :entry, inverse_of: :write_off
  belongs_to :household
  belongs_to :debtor_envelope, class_name: "Envelope"
  belongs_to :creditor_envelope, class_name: "Envelope"

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validate :two_envelopes
  validate :pair_in_household

  private
    def two_envelopes
      errors.add(:creditor_envelope, "must be another envelope") if debtor_envelope_id == creditor_envelope_id
    end

    def pair_in_household
      return if household.nil?
      ids = [ debtor_envelope_id, creditor_envelope_id ].uniq
      errors.add(:debtor_envelope, "must be this household's") unless household.envelopes.where(id: ids).count == ids.size
    end
end
