# The loan's history (D5, R12): who did what and when. Disbursed and repaid
# events also link the ledger: entry = the household's entry, pocket_entry =
# the borrower's pocket entry (personal loans). A repayment counts while its
# household entry is not undone.
#
# Household members read these. Nothing here ever holds a pocket balance.
class LoanEvent < ApplicationRecord
  KINDS = %w[requested approved declined cancelled disbursed disbursement_undone repaid repayment_undone
             skipped rescheduled forgiven closed reopened].freeze

  belongs_to :loan, inverse_of: :events
  belongs_to :household
  belongs_to :actor, class_name: "User"
  belongs_to :entry, optional: true
  belongs_to :pocket_entry, class_name: "Entry", optional: true

  encrypts :note

  validates :kind, inclusion: { in: KINDS }
  validates :note, length: { maximum: 500 }

  scope :repayments, -> { where(kind: "repaid").joins(:entry).where(entries: { voided_at: nil }) }
  scope :forgiveness, -> { where(kind: "forgiven") }

  # AE5: "Kuda repaid $183.33 — Phone, 4 of 12". Plain words for the history.
  def summary
    fmt = ->(c) { household.format_money(c) }
    who = actor.display_name
    case kind
    when "requested" then "#{who} asked to borrow #{fmt.(amount_cents)}: #{loan.label}"
    when "approved" then details["auto"] ? "No approval needed: #{who} is the only member" : "#{who} approved"
    when "declined" then "#{who} declined"
    when "cancelled" then "#{who} cancelled the request"
    when "disbursed" then "#{fmt.(amount_cents)} left the piggy for #{loan.personal? ? "#{loan.borrower.display_name}'s pocket" : loan.destination_envelope.name}"
    when "disbursement_undone" then "#{who} undid the loan; #{fmt.(amount_cents)} went back to the piggy"
    when "repaid" then "#{who} repaid #{fmt.(amount_cents)} — #{loan.label}, #{details["of"]}"
    when "repayment_undone" then "#{who} undid a repayment of #{fmt.(amount_cents)}"
    when "skipped" then "#{who} skipped instalment #{details["position"]}; the plan ends a month later"
    when "rescheduled" then "#{who} spread the rest over #{details["months"]} #{"month".pluralize(details["months"].to_i)}"
    when "forgiven" then "#{who} forgave #{fmt.(amount_cents)}"
    when "closed" then "Paid off"
    when "reopened" then "Reopened after an undo"
    end
  end
end
