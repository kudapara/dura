# The detail of an exchange entry (multi-currency design D3, R7): which
# envelopes, how much left in one currency and how much arrived in the other.
# The rate is never stored; it is derived from the two amounts, exactly.
class Exchange < ApplicationRecord
  belongs_to :entry
  belongs_to :household
  belongs_to :from_envelope, class_name: "Envelope"
  belongs_to :to_envelope, class_name: "Envelope"

  validates :from_cents, :to_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :fee_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  scope :live, -> { joins(:entry).where(entries: { voided_at: nil, reversed_entry_id: nil }) }

  def from_money = Money.new(from_cents, from_currency_code)
  def to_money = Money.new(to_cents, to_currency_code)
  def rate = Money::Rate.between(from_money, to_money)

  # "Changed $1 to ZiG30".
  def summary(household)
    "Changed #{household.format_money(from_cents, from_currency_code)} to #{household.format_money(to_cents, to_currency_code)}"
  end
end
