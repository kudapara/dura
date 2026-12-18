# The detail of an "investment" entry: which investment, which envelope paid,
# how much went toward it (principal) and how much was extra costs (charges).
# principal + charges is what left the envelope. The ledger entry carries the
# money; this row says what it was for.
class InvestmentPayment < ApplicationRecord
  belongs_to :entry, inverse_of: :investment_payment
  belongs_to :household
  belongs_to :investment, inverse_of: :payments
  belongs_to :envelope
  has_many :charges, class_name: "InvestmentCharge", dependent: :delete_all, inverse_of: :investment_payment

  validates :principal_cents, :charges_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :something_paid
  validate :charges_add_up

  # Payments that still count: the entry has not been undone.
  scope :live, -> { joins(:entry).where(entries: { voided_at: nil }) }
  scope :newest_first, -> { joins(:entry).order("entries.occurred_at DESC, entries.id DESC") }

  def total_cents = principal_cents + charges_cents

  private
    def something_paid
      errors.add(:base, "Enter an amount or a cost.") unless total_cents.positive?
    end

    def charges_add_up
      errors.add(:charges_cents, "must be the sum of the costs") if charges.sum(&:amount_cents) != charges_cents
    end
end
