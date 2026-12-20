# One thing a household buys ("Bread", "Cooking oil"), whatever the brand,
# size or spelling on the slip. The household's own catalogue: every purchase
# line points at one, which is what makes "how often do we buy this" a count.
# Loaded only through Current.household (tenancy), like every tenant record.
class Product < ApplicationRecord
  NAME_LENGTH = 60

  belongs_to :household
  has_many :purchase_lines, dependent: :restrict_with_error

  normalizes :name, with: ->(n) { n.to_s.squish }

  validates :name, presence: true, length: { maximum: NAME_LENGTH }
  validates :key, presence: true
  validates :aisle, inclusion: { in: Groceries::Aisles::KEYS }

  def aisle_label = Groceries::Aisles.label(aisle)
end
