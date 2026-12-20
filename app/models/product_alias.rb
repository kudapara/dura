# A merge, remembered: a name that was once its own product and now lands on
# the product it was merged into (Catalogue::Merge, Catalogue::Products).
class ProductAlias < ApplicationRecord
  belongs_to :household
  belongs_to :product

  validates :key, presence: true
end
