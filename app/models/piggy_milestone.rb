class PiggyMilestone < ApplicationRecord
  THRESHOLDS = [ 25, 50, 75, 100 ].freeze
  belongs_to :household
  belongs_to :envelope
  validates :threshold, inclusion: { in: THRESHOLDS }
end
