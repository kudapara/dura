# One extra cost on an investment payment: a bank charge, a platform fee, a
# tax. The cost type is the household's own (ChargeType).
class InvestmentCharge < ApplicationRecord
  belongs_to :investment_payment, inverse_of: :charges
  belongs_to :household
  belongs_to :charge_type

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
end
