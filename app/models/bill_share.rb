# One member's part in a bill (Bill#split). An "equal" bill keeps a row per
# responsible member with no share_cents; a "custom" one keeps each member's
# share in cents, adding up to the bill's amount. A bill shared by everyone
# keeps no rows at all, so existing bills need nothing. Written only by
# Bills::Responsibility.
class BillShare < ApplicationRecord
  belongs_to :household
  belongs_to :bill
  belongs_to :user

  validates :user_id, uniqueness: { scope: :bill_id }
  validates :share_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
end
