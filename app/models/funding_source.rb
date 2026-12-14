class FundingSource < ApplicationRecord
  DEFAULTS = %w[Payoneer FNB Other].freeze

  belongs_to :household
  normalizes :name, with: ->(n) { n.to_s.strip }
  validates :name, presence: true, length: { maximum: 40 }

  # R13: "FNB Rand" is Rand. Defaults to the household's home currency.
  before_validation -> { self.currency_code = household&.currency_code if currency_code.blank? }
  validate -> { errors.add(:currency_code, "isn't a currency Dura knows") unless currency_code == household&.currency_code || Money::Currency.known?(currency_code) }

  scope :active, -> { where(archived_at: nil).order(:id) }
end
