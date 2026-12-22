# One due date of a bill. It is a plan row: state is derived, never stored
# (except "skipped", which is a decision, not money).
#
#   unpaid    nothing paid yet
#   part_paid some of it is paid
#   paid      paid_cents >= amount_cents
#   skipped   not this time (skipped_at); a skipped occurrence is never "due"
#
# Payments point at ledger entries. A voided entry (an undone spend) stops
# counting, so an undo reopens the occurrence by itself.
class BillOccurrence < ApplicationRecord
  belongs_to :household
  belongs_to :bill
  has_many :payments, class_name: "BillPayment", dependent: :delete_all

  validates :due_on, presence: true
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }

  scope :ordered, -> { order(:due_on, :id) }

  def skipped? = skipped_at.present?

  # Live payments only: a spend that was undone no longer pays anything.
  def paid_cents
    if payments.loaded?
      payments.sum { |p| p.entry && !p.entry.voided? ? p.amount_cents : 0 }
    else
      payments.joins(:entry).where(entries: { voided_at: nil }).sum(:amount_cents)
    end
  end

  def remaining_cents = [ amount_cents - paid_cents, 0 ].max

  def state
    return "skipped" if skipped?
    paid = paid_cents
    return "paid" if paid >= amount_cents
    paid.positive? ? "part_paid" : "unpaid"
  end

  def paid? = state == "paid"
  def open? = !skipped? && !paid?

  # Still to pay, and its envelope does not hold enough to pay it.
  def short? = open? && bill.envelope.balance_cents < remaining_cents

  def overdue?(today = household.today) = open? && due_on < today
end
