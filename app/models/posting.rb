class Posting < ApplicationRecord
  ACCOUNT_TYPES = %w[Envelope External].freeze

  belongs_to :entry, inverse_of: :postings
  belongs_to :household

  validates :account_type, inclusion: { in: ACCOUNT_TYPES }
  validates :account_id, presence: true
  validates :account_id, inclusion: { in: Entry::EXTERNAL_ACCOUNTS }, if: -> { account_type == "External" }
  validates :amount_cents, numericality: { only_integer: true, other_than: 0 }
  validates :currency_code, presence: true
  validate :envelope_currency, if: -> { account_type == "Envelope" && currency_code.present? }

  scope :for_envelopes, -> { where(account_type: "Envelope") }

  def envelope_id = account_type == "Envelope" ? account_id.to_i : nil

  private
    # R2: a posting to an envelope carries that envelope's currency (the
    # postings_envelope_currency trigger checks it again at commit).
    def envelope_currency
      held = Envelope.where(household_id: household_id, id: account_id.to_i).pick(:currency_code)
      errors.add(:currency_code, "must be the envelope's currency (#{held})") if held && held != currency_code
    end
end
