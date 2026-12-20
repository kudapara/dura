# One bought line: a product, what the line cost, and the spend that paid for
# it. A record about a spend, never money. It counts only while its entry is
# live, so undoing the spend takes its lines out of every count.
class PurchaseLine < ApplicationRecord
  SOURCES = %w[receipt list manual].freeze

  belongs_to :household
  belongs_to :product
  belongs_to :entry
  belongs_to :receipt_scan, optional: true
  belongs_to :grocery_item, optional: true

  validates :source, inclusion: { in: SOURCES }
  validates :name, presence: true
  validates :purchased_on, presence: true
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :quantity, numericality: { greater_than: 0 }, allow_nil: true

  scope :live, -> { joins(:entry).merge(Entry.live) }
  # A printed price, not a share of the spend: what price figures are built on.
  scope :priced, -> { where(estimated: false) }

  # What one unit cost, when the number of units is known.
  def unit_price_cents = quantity ? (amount_cents / quantity).round : nil
end
