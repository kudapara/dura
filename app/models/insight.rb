class Insight < ApplicationRecord
  belongs_to :household
  KINDS = %w[weekly heads_up].freeze

  validates :kind, inclusion: { in: KINDS }

  scope :weekly, -> { where(kind: "weekly") }
  scope :heads_up, -> { where(kind: "heads_up") }
  scope :visible, -> { where(dismissed_at: nil).order(period_start: :desc) }
end
