module Mukando
  # One involved member's answer to an entry (R22, M4). The recorder's own
  # involvement is confirmed when the entry is written.
  class Confirmation < ApplicationRecord
    STATES = %w[pending confirmed disputed].freeze

    belongs_to :entry, class_name: "Mukando::Entry", inverse_of: :confirmations
    belongs_to :member, class_name: "Mukando::Member"

    # D-8: free text is encrypted at rest.
    encrypts :note

    normalizes :note, with: ->(n) { n.to_s.strip.presence }

    validates :state, inclusion: { in: STATES }
    validates :note, length: { maximum: Entry::NOTE_LIMIT }

    scope :pending, -> { where(state: "pending") }

    def pending? = state == "pending"
    def confirmed? = state == "confirmed"
    def disputed? = state == "disputed"
  end
end
