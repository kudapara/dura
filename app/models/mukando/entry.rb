module Mukando
  # One line in the group's book (M3). Money only ever moves between a member
  # and a named location, or between two locations:
  #
  #   contribution    member -> to_location     (round_cents + savings_cents)
  #   payout          from_location -> member   (that month's recipient)
  #   loan_out        from_location -> member   (the borrower; loan_id)
  #   loan_repayment  member -> to_location     (loan_id)
  #   handover        from_location -> to_location
  #   share_out       from_location -> member   (cycle end, M8)
  #   reversal        undoes reverses_id; moves nothing itself
  #   write_off       what member still owes at share-out, forgiven by the
  #                   group (M19, M21); moves nothing; the members who bear it confirm
  #
  # Status: pending until every involved member confirms (R22, R23);
  # disputed if any disputes (flagged to the keeper, R24); reversed once the
  # keeper reverses it. Only confirmed entries move confirmed balances. Rows
  # are never edited in place: the keeper reverses and re-records (D-8).
  class Entry < ApplicationRecord
    KINDS = %w[contribution payout loan_out loan_repayment handover share_out reversal write_off].freeze
    STATUSES = %w[pending confirmed disputed reversed].freeze
    INFLOWS = %w[contribution loan_repayment].freeze
    OUTFLOWS = %w[payout loan_out share_out].freeze
    NOTE_LIMIT = 500

    belongs_to :group, class_name: "Mukando::Group", inverse_of: :entries
    belongs_to :cycle, class_name: "Mukando::Cycle", inverse_of: :entries
    belongs_to :member, class_name: "Mukando::Member", optional: true
    belongs_to :from_location, class_name: "Mukando::Location", optional: true
    belongs_to :to_location, class_name: "Mukando::Location", optional: true
    belongs_to :loan, class_name: "Mukando::Loan", optional: true
    belongs_to :recorded_by_member, class_name: "Mukando::Member"
    belongs_to :reverses, class_name: "Mukando::Entry", optional: true
    has_one :reversal, class_name: "Mukando::Entry", foreign_key: :reverses_id, inverse_of: :reverses
    has_many :confirmations, -> { order(:id) }, class_name: "Mukando::Confirmation", inverse_of: :entry

    # D-8: free text is encrypted at rest.
    encrypts :note

    normalizes :note, with: ->(n) { n.to_s.strip.presence }

    validates :kind, inclusion: { in: KINDS }
    validates :status, inclusion: { in: STATUSES }
    validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
    validates :note, length: { maximum: NOTE_LIMIT }

    scope :confirmed, -> { where(status: "confirmed") }
    # Waiting on someone: pending or disputed (never in confirmed totals).
    scope :waiting, -> { where(status: %w[pending disputed]) }
    # Money-moving rows that still stand (any status but reversed).
    scope :standing, -> { where.not(kind: "reversal").where.not(status: "reversed") }
    scope :newest_first, -> { order(occurred_on: :desc, id: :desc) }

    def pending? = status == "pending"
    def confirmed? = status == "confirmed"
    def disputed? = status == "disputed"
    def reversed? = status == "reversed"
    def waiting? = pending? || disputed?
    def reversal? = kind == "reversal"

    # Recomputed from the confirmations after each decision.
    def refresh_status!
      return if reversed? || reversal?
      states = confirmations.reload.map(&:state)
      update!(status: states.include?("disputed") ? "disputed" : (states.all?("confirmed") ? "confirmed" : "pending"))
    end

    def label
      who = member&.display_name
      case kind
      when "contribution" then "#{who} paid in#{" for month #{month_index + 1}" if month_index}"
      when "payout" then "Payout to #{who}#{" for month #{month_index + 1}" if month_index}"
      when "loan_out" then "Loan to #{who}"
      when "loan_repayment" then "#{who} repaid her loan"
      when "handover" then "Handover from #{from_location.label} to #{to_location.label}"
      when "share_out" then "Share-out to #{who}"
      when "reversal" then "Reversed: #{reverses.label}"
      when "write_off" then "Write-off of what #{who} still owed"
      end
    end
  end
end
