class Stamp < ApplicationRecord
  belongs_to :household
  validates :key, presence: true, uniqueness: { scope: :household_id }
end
