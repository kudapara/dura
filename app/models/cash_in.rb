class CashIn < ApplicationRecord
  belongs_to :entry
  belongs_to :household
  belongs_to :funding_source

  # The cash and the electronic money it came from may be in two currencies
  # (R12); a cost of exchanging only exists when they are the same one.
  def cross_currency? = electronic_currency_code.present? && electronic_currency_code != currency_code
  def exchange_cost_cents = cross_currency? ? 0 : electronic_cents - cash_cents
end
