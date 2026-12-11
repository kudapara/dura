# What a household has committed to pay and when (rent, school fees, DStv, a
# lay-by). A bill is a plan, not money: the ledger stays the truth and nothing
# moves until a spend pays an occurrence (Bills::Pay).
#
# due_on is the anchor. A repeat steps from it (weekly +7 days; monthly and
# yearly keep its day, clamped to the month's end: the 31st is the 28th in
# February and the 31st again in March). The household's month_start_day only
# decides which month an occurrence is counted in (Household#month_range).
class Bill < ApplicationRecord
  REPEATS = %w[none weekly monthly yearly].freeze
  NAME_LENGTH = 60

  belongs_to :household
  belongs_to :envelope
  belongs_to :created_by, class_name: "User"
  has_many :occurrences, -> { order(:due_on, :id) }, class_name: "BillOccurrence", dependent: :delete_all

  encrypts :note
  normalizes :name, with: ->(n) { n.to_s.squish }

  validates :name, presence: true, length: { maximum: NAME_LENGTH }
  validates :repeat, inclusion: { in: REPEATS }
  validates :due_on, presence: true
  validates :note, length: { maximum: 1000 }
  validate :amount_is_positive
  validate :envelope_in_household

  scope :active, -> { where(archived_at: nil) }
  scope :ordered, -> { order(:due_on, :id) }

  def archived? = archived_at.present?
  def repeating? = repeat != "none"

  # The form's amount field, in currency units. Money.parse turns "12.50"
  # into cents; an unparseable value leaves amount_cents nil (or as given).
  def amount = amount_cents && Money.to_input(amount_cents)
  def amount=(value)
    self.amount_cents = Money.parse(value.to_s)
  end

  # The nth due date, counting the first (due_on) as 0. Keeps the anchor day,
  # so month ends never drift (31 Jan -> 28 Feb -> 31 Mar).
  def occurrence_date(n)
    case repeat
    when "weekly" then due_on + 7 * n
    when "monthly" then anchored_month(n)
    when "yearly" then anchored_month(12 * n)
    else
      raise ArgumentError, "a bill that doesn't repeat has one due date" if n.positive?
      due_on
    end
  end

  # Due dates in from..to, inclusive. Cheap enough to walk: a weekly bill is
  # 52 steps a year and only active bills are walked.
  def due_dates_between(from, to)
    return [] if due_on > to || from > to
    dates = []
    n = 0
    loop do
      date = occurrence_date(n)
      break if date > to
      dates << date if date >= from
      n += 1
      break if repeat == "none"
    end
    dates
  end

  # What is still promised from this bill in a range, ignoring payments: the
  # sum of its occurrence amounts. Bills::Month subtracts what is paid.
  def committed_in(range)
    due_dates_between(range.begin.to_date, range.end.to_date).sum { amount_cents }
  end

  private
    def anchored_month(months)
      month = due_on.month - 1 + months
      year = due_on.year + month / 12
      month = month % 12 + 1
      day = [ due_on.day, Date.new(year, month, -1).day ].min
      Date.new(year, month, day)
    end

    def envelope_in_household
      return if envelope.nil? || envelope.household_id == household_id
      errors.add(:envelope, "must be one of this household's envelopes")
    end

    def amount_is_positive
      errors.add(:amount, "must be more than zero") unless amount_cents.is_a?(Integer) && amount_cents.positive?
    end
end
