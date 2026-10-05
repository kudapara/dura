class CashCount < ApplicationRecord
  REASONS = {
    "forgot_spend" => "Forgot to record a spend",
    "change_not_recorded" => "Change not recorded",
    "lost" => "Lost",
    "found_extra" => "Found extra",
    "other" => "Other"
  }.freeze

  belongs_to :household
  belongs_to :envelope
  belongs_to :entry, optional: true
  belongs_to :counted_by, class_name: "User"

  validates :reason, inclusion: { in: REASONS.keys }, allow_nil: true

  scope :matching, -> { where("counted_cents = expected_cents") }
  scope :discrepancies, -> { where("counted_cents <> expected_cents") }

  def difference_cents = counted_cents - expected_cents
  def matched? = difference_cents.zero?
end
