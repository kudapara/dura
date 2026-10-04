class CashIn < ApplicationRecord
  belongs_to :entry
  belongs_to :household
  belongs_to :funding_source

  def exchange_cost_cents = electronic_cents - cash_cents
end
