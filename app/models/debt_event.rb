# A debt's history, in plain words: added, a payment, a statement correction,
# paid off, archived, reopened. balance_after_cents is the balance once the
# event applied, so the history explains today's figure. entry is the spend a
# payment also recorded (Debts::Pay, record_spend), if any.
class DebtEvent < ApplicationRecord
  KINDS = %w[added payment corrected paid_off archived reopened].freeze

  belongs_to :debt, inverse_of: :events
  belongs_to :household
  belongs_to :actor, class_name: "User"
  belongs_to :entry, optional: true

  encrypts :note

  validates :kind, inclusion: { in: KINDS }
  validates :note, length: { maximum: 500 }
  validates :occurred_on, presence: true

  def summary
    fmt = ->(c) { household.format_money(c) }
    who = actor.display_name
    case kind
    when "added" then "#{who} added it with #{fmt.(balance_after_cents)} owed"
    when "payment" then "#{who} paid #{fmt.(amount_cents)}#{" (also recorded as a spend)" if entry_id}; #{fmt.(balance_after_cents)} left"
    when "corrected" then "#{who} corrected the balance to #{fmt.(balance_after_cents)}"
    when "paid_off" then "Paid off"
    when "archived" then "#{who} archived it"
    when "reopened" then "#{who} reopened it"
    end
  end
end
