# Money the household owes OUTSIDE Dura: a credit card, a store account, a bank
# loan, money from family. A debt is a record of what was agreed and what the
# household says the balance is; it is never a bank balance and it never moves
# money. Logging a payment can also record an ordinary spend (Debts::Pay), and
# that is the only way a debt touches the ledger.
#
# rate_bps is the annual percentage rate (2450 = 24.5% a year). The payoff
# planner (Debts::Plan) compounds it monthly on the declining balance.
# Every balance change writes a DebtEvent, so the history explains the figure.
class Debt < ApplicationRecord
  KINDS = %w[credit_card store_account bank_loan family other].freeze
  KIND_LABELS = {
    "credit_card" => "Credit card", "store_account" => "Store account", "bank_loan" => "Bank loan",
    "family" => "Family or friend", "other" => "Other"
  }.freeze
  STATUSES = %w[active paid_off archived].freeze
  NAME_LENGTH = 60
  LENDER_LENGTH = 60
  MAX_RATE_BPS = 100_000 # 1000% a year: anything above is a typo

  belongs_to :household
  belongs_to :created_by, class_name: "User"
  has_many :events, -> { order(:created_at, :id) }, class_name: "DebtEvent", dependent: :delete_all, inverse_of: :debt

  encrypts :note

  normalizes :name, with: ->(n) { n.to_s.squish }
  normalizes :lender, with: ->(l) { l.to_s.squish.presence }

  validates :name, presence: true, length: { maximum: NAME_LENGTH }
  validates :lender, length: { maximum: LENDER_LENGTH }
  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :balance_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :minimum_payment_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :rate_bps, numericality: { only_integer: true, in: 0..MAX_RATE_BPS, message: "must be between 0% and 1000% a year" }
  validates :due_day, numericality: { only_integer: true, in: 1..31 }, allow_nil: true
  validates :note, length: { maximum: 1000 }

  scope :active, -> { where(status: "active") }
  scope :ordered, -> { order(:name, :id) }

  def active? = status == "active"
  def paid_off? = status == "paid_off"
  def archived? = status == "archived"

  def kind_label = KIND_LABELS.fetch(kind, "Other")

  # "24.5%" or "0% (no interest)", read by people.
  def rate_label = rate_bps.zero? ? Loan::NO_INTEREST : "#{Loan.format_rate(rate_bps)} a year"

  # The form's fields, in currency units and percent. Unparseable input leaves
  # the cents nil so validation says so.
  def balance = balance_cents && Money.to_input(balance_cents)
  def balance=(value)
    self.balance_cents = Money.parse(value.to_s)
  end

  def minimum_payment = minimum_payment_cents && Money.to_input(minimum_payment_cents)
  def minimum_payment=(value)
    self.minimum_payment_cents = value.to_s.strip.empty? ? 0 : Money.parse(value.to_s)
  end

  def rate = rate_bps && (rate_bps.zero? ? "" : (BigDecimal(rate_bps) / 100).to_s("F").sub(/\.0\z/, ""))
  def rate=(value)
    self.rate_bps = Loan.parse_rate(value)
  end

  # Monthly interest on the current balance, as the planner rounds it.
  def monthly_interest_cents = Debts::Plan.monthly_interest(balance_cents, rate_bps)

  # One row for the planner.
  def plan_item
    Debts::Plan::Item.new(key: "debt-#{id}", name: name, balance_cents: balance_cents, annual_rate_bps: rate_bps,
      minimum_cents: minimum_payment_cents, schedule: nil, source: :external, record: self)
  end
end
