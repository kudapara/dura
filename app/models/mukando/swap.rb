module Mukando
  # Two members swap payout months when both agree (R39, M6): one asks, the
  # other accepts. The row is the record of who agreed and when.
  class Swap < ApplicationRecord
    STATUSES = %w[pending accepted declined cancelled].freeze

    belongs_to :cycle, class_name: "Mukando::Cycle", inverse_of: :swaps
    belongs_to :asked_by_member, class_name: "Mukando::Member"
    belongs_to :with_member, class_name: "Mukando::Member"

    validates :status, inclusion: { in: STATUSES }

    scope :pending, -> { where(status: "pending") }

    def pending? = status == "pending"
  end
end
