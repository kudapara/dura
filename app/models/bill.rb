# What a household has committed to pay and when (rent, school fees, DStv, a
# lay-by). A bill is a plan, not money: the ledger stays the truth and nothing
# moves until a spend pays an occurrence (Bills::Pay).
#
# due_on is the anchor. A repeat steps from it (weekly +7 days; monthly and
# yearly keep its day, clamped to the month's end: the 31st is the 28th in
# February and the 31st again in March). The household's month_start_day only
# decides which month an occurrence is counted in (Household#month_range).
class Bill < ApplicationRecord
  include RepeatSchedule

  REPEATS = RepeatSchedule::REPEATS
  NAME_LENGTH = 60
  # Whose bill it is (Bills::Responsibility writes it, Bills::Split does the
  # cents): everyone (every member, equal shares, no bill_shares rows), equal
  # (the members in bill_shares, equal shares; one member = theirs alone) or
  # custom (each member's share_cents, adding up to the amount).
  SPLITS = %w[everyone equal custom].freeze

  belongs_to :household
  belongs_to :envelope
  belongs_to :created_by, class_name: "User"
  has_many :occurrences, -> { order(:due_on, :id) }, class_name: "BillOccurrence", dependent: :delete_all
  has_many :shares, -> { order(:user_id) }, class_name: "BillShare", dependent: :delete_all

  encrypts :note
  normalizes :name, with: ->(n) { n.to_s.squish }

  validates :name, presence: true, length: { maximum: NAME_LENGTH }
  validates :repeat, inclusion: { in: REPEATS }
  validates :due_on, presence: true
  validates :split, inclusion: { in: SPLITS }
  validates :note, length: { maximum: 1000 }
  validate :amount_is_positive
  validate :envelope_in_household
  validate :currency_unchanged_once_paid, on: :update

  # Multi-currency (slice 7): a bill is in the currency of the envelope that
  # pays it, and follows the envelope if the bill moves to another. It never
  # stores a rate: paying from another currency is exchange, then pay.
  before_validation -> { self.currency_code = envelope.currency_code if envelope && (currency_code.blank? || envelope_id_changed?) }

  scope :active, -> { where(archived_at: nil) }
  scope :ordered, -> { order(:due_on, :id) }

  def archived? = archived_at.present?
  def format_money(cents = amount_cents) = household.format_money(cents, currency_code)
  def repeat_anchor = due_on

  # The form's amount field, in currency units. Money.parse turns "12.50"
  # into cents; an unparseable value leaves amount_cents nil (or as given).
  def amount = amount_cents && Money.to_input(amount_cents)
  def amount=(value)
    self.amount_cents = Money.parse(value.to_s)
  end

  # What is still promised from this bill in a range, ignoring payments: the
  # sum of its occurrence amounts. Bills::Month subtracts what is paid.
  def committed_in(range)
    due_dates_between(range.begin.to_date, range.end.to_date).sum { amount_cents }
  end

  def everyone? = split == "everyone"

  # The members responsible for this bill, given the household's current
  # member ids (sorted). Someone who has left stops counting; if nobody named
  # is left, the bill falls back to everyone.
  def responsible_user_ids(member_ids)
    return member_ids if everyone?
    ids = shares.map(&:user_id) & member_ids
    ids.empty? ? member_ids : ids
  end

  # { user_id => cents } for one due date's amount. A custom split is used
  # as entered when the amount is the bill's own; a due date changed on its
  # own ("this one") is apportioned in the same proportions (Bills::Split).
  def shares_for(amount_cents, member_ids)
    ids = responsible_user_ids(member_ids)
    if split == "custom" && shares.any? { |s| ids.include?(s.user_id) && s.share_cents.to_i.positive? }
      weights = shares.select { |s| ids.include?(s.user_id) }.to_h { |s| [ s.user_id, s.share_cents.to_i ] }
      return weights if weights.values.sum == amount_cents
      Bills::Split.apportion(amount_cents, weights)
    else
      Bills::Split.equal(amount_cents, ids)
    end
  end

  private
    def envelope_in_household
      return if envelope.nil? || envelope.household_id == household_id
      errors.add(:envelope, "must be one of this household's envelopes")
    end

    def amount_is_positive
      errors.add(:amount, "must be more than zero") unless amount_cents.is_a?(Integer) && amount_cents.positive?
    end

    # The payments already recorded are in its currency: moving the bill to
    # another-currency envelope would relabel them (same guard as
    # Envelope#currency_unchanged_once_used).
    def currency_unchanged_once_paid
      return unless currency_code_changed?
      if BillOccurrence.where(bill_id: id).joins(:payments).exists?
        errors.add(:currency_code, "can't change once a payment was recorded")
      end
    end
end
