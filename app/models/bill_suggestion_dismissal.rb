# "Not a bill": the household turned this suggestion down, so it is not made
# again (Catalogue::BillSuggestions).
class BillSuggestionDismissal < ApplicationRecord
  belongs_to :household
  belongs_to :product
end
