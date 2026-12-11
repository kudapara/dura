# A spend that paid (part of) a bill occurrence. The money is the entry's; this
# row only links it to the plan. One entry can pay at most once per occurrence.
class BillPayment < ApplicationRecord
  belongs_to :household
  belongs_to :bill_occurrence
  belongs_to :entry

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :entry_id, uniqueness: { scope: :bill_occurrence_id }
end
