class ReceiptScanItem < ApplicationRecord
  belongs_to :receipt_scan, inverse_of: :items
  belongs_to :envelope, optional: true

  normalizes :name, with: ->(n) { n.to_s.squish.first(80) }

  validates :name, presence: true
  validates :amount_cents, numericality: { only_integer: true }
end
