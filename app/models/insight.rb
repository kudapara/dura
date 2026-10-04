class Insight < ApplicationRecord
  belongs_to :household
  scope :visible, -> { where(dismissed_at: nil).order(period_start: :desc) }
end
