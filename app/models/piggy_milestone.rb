class PiggyMilestone < ApplicationRecord
  # A crossed threshold for an envelope's savings goal. The piggy bank is
  # just the envelope every household has; any envelope with a goal earns
  # these. Rows are keyed by goal_cents, so a new target starts them over, and
  # the unique index makes each threshold fire once per goal.
  THRESHOLDS = [ 25, 50, 75, 100 ].freeze
  belongs_to :household
  belongs_to :envelope
  validates :threshold, inclusion: { in: THRESHOLDS }
end
