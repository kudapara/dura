# Something the household pays into over time and keeps: a stand, a car,
# shares. Requirements: docs/brainstorms/2026-12-18-investments-requirements.md
#
# An investment is a record, never an envelope: it holds no cash, so it is in
# no cash total and no cash count. Money reaches it only through a payment
# (Investments::Pay), which is one ledger entry out of an envelope.
#
# What has been paid is never stored. It is paid_before_cents (what was paid
# before Dura) plus the payments whose entry has not been undone, so undoing
# a payment needs no bookkeeping here. Investments::Summary does the sums.
class Investment < ApplicationRecord
  STATUSES = %w[active archived].freeze
  NAME_LENGTH = 60
  PAYEE_LENGTH = 60
  MAX_CENTS = 100_000_000_000 # a billion: anything above is a typo

  belongs_to :household
  belongs_to :created_by, class_name: "User"
  # The envelope payments usually come from. A default on the form, no more.
  belongs_to :envelope, optional: true
  has_many :payments, class_name: "InvestmentPayment", dependent: :delete_all, inverse_of: :investment

  encrypts :note

  normalizes :name, with: ->(n) { n.to_s.squish }
  normalizes :payee, with: ->(p) { p.to_s.squish.presence }

  validates :name, presence: true, length: { maximum: NAME_LENGTH }
  validates :payee, length: { maximum: PAYEE_LENGTH }
  validates :status, inclusion: { in: STATUSES }
  validates :price_cents, :monthly_payment_cents, :paid_before_cents,
    numericality: { only_integer: true, in: 0..MAX_CENTS, message: "must be an amount, zero or more" }
  validates :note, length: { maximum: 1000 }
  validate :currency_known
  validate :currency_unchanged_once_paid, on: :update
  validate :envelope_fits
  validate :paid_before_within_price

  before_validation -> { self.currency_code = envelope&.currency_code || household&.currency_code if currency_code.blank? }

  scope :active, -> { where(status: "active") }
  scope :archived, -> { where(status: "archived") }
  scope :ordered, -> { order(:created_at, :id) }

  def active? = status == "active"
  def archived? = status == "archived"
  # With a price there is something to finish (a stand); without one it is
  # open-ended (shares) and only ever counts what went in.
  def priced? = price_cents.to_i.positive?

  def format_money(cents) = household.format_money(cents, currency_code)

  # The form's fields, in currency units. Unparseable input leaves the cents
  # nil so validation says so; blank is zero.
  %i[price monthly_payment paid_before].each do |field|
    define_method(field) { (cents = public_send("#{field}_cents")) && (cents.zero? ? "" : Money.to_input(cents)) }
    define_method("#{field}=") { |value| public_send("#{field}_cents=", value.to_s.strip.empty? ? 0 : Money.parse(value.to_s)) }
  end

  def summary(today: nil) = Investments::Summary.new(self, today: today)

  private
    def currency_known
      return if currency_code == household&.currency_code
      errors.add(:currency_code, "isn't a currency Dura knows") unless Money::Currency.known?(currency_code)
    end

    def currency_unchanged_once_paid
      errors.add(:currency_code, "can't change once a payment is recorded") if currency_code_changed? && payments.exists?
    end

    def envelope_fits
      return if envelope_id.nil?
      if envelope.nil? || envelope.household_id != household_id || envelope.piggy?
        errors.add(:envelope, "must be one of this household's envelopes")
      elsif envelope.currency_code != currency_code
        errors.add(:envelope, "holds #{envelope.currency.name}; this is paid in #{household.currency_for(currency_code).name}")
      end
    end

    def paid_before_within_price
      return unless priced? && paid_before_cents.to_i > price_cents
      errors.add(:paid_before, "is more than the full price")
    end
end
