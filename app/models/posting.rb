class Posting < ApplicationRecord
  ACCOUNT_TYPES = %w[Envelope External].freeze

  belongs_to :entry, inverse_of: :postings
  belongs_to :household

  validates :account_type, inclusion: { in: ACCOUNT_TYPES }
  validates :account_id, presence: true
  validates :account_id, inclusion: { in: Entry::EXTERNAL_ACCOUNTS }, if: -> { account_type == "External" }
  validates :amount_cents, numericality: { only_integer: true, other_than: 0 }

  scope :for_envelopes, -> { where(account_type: "Envelope") }

  def envelope_id = account_type == "Envelope" ? account_id.to_i : nil
end
