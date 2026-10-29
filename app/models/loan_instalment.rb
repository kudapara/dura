# One month of a loan's agreed plan. Amounts sum to the loan's total; whether
# it is paid is derived (Loans::Schedule), never stored.
class LoanInstalment < ApplicationRecord
  belongs_to :loan, inverse_of: :instalments
  belongs_to :household

  validates :position, numericality: { only_integer: true, greater_than: 0 }
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :due_on, presence: true
end
