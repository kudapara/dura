# Money the household knows is coming, and when (a salary, a client payment).
# It is a PLAN, like a bill: nothing moves and no balance changes until the
# cash-in is actually recorded. Each expected date is an
# expected_income_occurrence row, and an arriving cash-in can be linked to it
# (ExpectedIncomes::Match), so "did it come?" is answered by the ledger.
#
# expected_on is the anchor. A repeat steps from it (weekly +7 days; monthly
# and yearly keep its day, clamped to the month's end), exactly as a bill does
# (RepeatSchedule). The household's month_start_day decides which month an
# occurrence is counted in.
class ExpectedIncome < ApplicationRecord
  include RepeatSchedule

  NAME_LENGTH = 60

  belongs_to :household
  belongs_to :funding_source
  belongs_to :created_by, class_name: "User"
  has_many :occurrences, -> { order(:expected_on, :id) }, class_name: "ExpectedIncomeOccurrence", dependent: :delete_all

  encrypts :note
  normalizes :name, with: ->(n) { n.to_s.squish }

  validates :name, presence: true, length: { maximum: NAME_LENGTH }
  validates :repeat, inclusion: { in: REPEATS }
  validates :expected_on, presence: true
  validates :note, length: { maximum: 1000 }
  validate :amount_is_positive
  validate :funding_source_in_household
  validate -> { errors.add(:currency_code, "isn't a currency Dura knows") unless currency_code == household&.currency_code || Money::Currency.known?(currency_code) }

  # Multi-currency (slice 7): the currency of the account it arrives in, by
  # default the funding source's ("FNB Rand" is Rand).
  before_validation -> { self.currency_code = funding_source&.currency_code if currency_code.blank? || (funding_source_id_changed? && !currency_code_changed?) }

  scope :active, -> { where(archived_at: nil) }
  scope :ordered, -> { order(:expected_on, :id) }

  def archived? = archived_at.present?
  def format_money(cents = amount_cents) = household.format_money(cents, currency_code)
  def repeat_anchor = expected_on

  # The form's amount field, in currency units (Money.parse turns "12.50"
  # into cents).
  def amount = amount_cents && Money.to_input(amount_cents)
  def amount=(value)
    self.amount_cents = Money.parse(value.to_s)
  end

  private
    def funding_source_in_household
      return if funding_source.nil? || funding_source.household_id == household_id
      errors.add(:funding_source, "must be one of this household's funding sources")
    end

    def amount_is_positive
      errors.add(:amount, "must be more than zero") unless amount_cents.is_a?(Integer) && amount_cents.positive?
    end
end
