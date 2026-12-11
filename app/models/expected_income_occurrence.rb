# One expected pay date. It is a plan row: whether it arrived is derived from
# received_entry (the cash-in linked to it), never a stored tick. A voided
# entry (an undone cash-in) stops counting, so an undo reopens the expectation
# by itself.
class ExpectedIncomeOccurrence < ApplicationRecord
  belongs_to :household
  belongs_to :expected_income
  belongs_to :received_entry, class_name: "Entry", optional: true

  validates :expected_on, presence: true
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }

  scope :ordered, -> { order(:expected_on, :id) }

  # received_entry may be preloaded; read voided_at from it without a query.
  def received?
    received_entry.present? && !received_entry.voided?
  end

  def open? = !received?

  def overdue?(today = household.today) = open? && expected_on < today
end
