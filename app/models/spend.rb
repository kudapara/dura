class Spend < ApplicationRecord
  belongs_to :entry
  belongs_to :household
  belongs_to :budget_envelope, class_name: "Envelope"
  belongs_to :cash_envelope, class_name: "Envelope"
  belongs_to :receipt_scan, optional: true

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }

  def borrowed? = budget_envelope_id != cash_envelope_id
end
