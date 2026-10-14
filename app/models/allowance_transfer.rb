# Links a shared household's allowance spend to the matching cash-in in the
# recipient's private pocket (Ledger::PayAllowance). Undoing the household
# spend undoes the pocket cash-in through this row. Only the pocket side ever
# reads it; the household sees a plain spend.
class AllowanceTransfer < ApplicationRecord
  belongs_to :household
  belongs_to :pocket, class_name: "Household"
  belongs_to :recipient, class_name: "User"
  belongs_to :spend_entry, class_name: "Entry"
  belongs_to :cash_in_entry, class_name: "Entry"
  belongs_to :created_by, class_name: "User"

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
end
