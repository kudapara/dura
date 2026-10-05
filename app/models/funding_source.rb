class FundingSource < ApplicationRecord
  DEFAULTS = %w[Payoneer FNB Other].freeze

  belongs_to :household
  normalizes :name, with: ->(n) { n.to_s.strip }
  validates :name, presence: true, length: { maximum: 40 }

  scope :active, -> { where(archived_at: nil).order(:id) }
end
