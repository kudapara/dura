# One weekly digest email per household, member and week (period_start is the
# household-local Monday). See Households::WeeklyDigestJob.
class WeeklyDigest < ApplicationRecord
  belongs_to :household
  belongs_to :user
end
