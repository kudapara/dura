# A loan from a shared household's piggy (tmp/BRIEF.md, tmp/BRIEF-ledger.md).
#
#   personal: one member borrows; the cash lands in their private pocket and is
#             repaid from it (D1, R4, R8).
#   joint:    the household borrows; the cash lands in a household envelope and
#             is repaid from household envelopes (R4, R7).
#
# Every loan starts as a request (D2). The terms are fixed when it is written
# and never recalculated (D3): total = principal + round(principal x rate),
# flat. What is paid and forgiven is derived from loan_events, so undoing a
# repayment reopens it.
class Loan < ApplicationRecord
  KINDS = %w[personal joint].freeze
  STATUSES = %w[pending declined cancelled open closed].freeze
  MAX_MONTHS = 60
  MAX_RATE_BPS = 10_000 # 100% flat: total interest never exceeds the principal (L-2)
  ANNUAL_WARNING_BPS = 500 # L-3, Legal P1-1: warn (never block) above 5% a year
  PURPOSE_LIMIT = 60

  belongs_to :household
  belongs_to :requested_by, class_name: "User"
  belongs_to :borrower, class_name: "User", optional: true
  belongs_to :destination_envelope, class_name: "Envelope", optional: true
  belongs_to :pocket, class_name: "Household", optional: true
  belongs_to :decided_by, class_name: "User", optional: true
  has_many :instalments, -> { order(:position) }, class_name: "LoanInstalment", inverse_of: :loan
  has_many :events, -> { order(:created_at, :id) }, class_name: "LoanEvent", inverse_of: :loan

  encrypts :purpose, :decision_note

  normalizes :purpose, with: ->(p) { p.to_s.strip.presence }

  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :principal_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :rate_bps, numericality: { only_integer: true, in: 0..MAX_RATE_BPS }
  validates :months, numericality: { only_integer: true, in: 1..MAX_MONTHS }
  validates :purpose, length: { maximum: PURPOSE_LIMIT }
  validates :decision_note, length: { maximum: 500 }

  scope :pending, -> { where(status: "pending") }
  scope :outstanding, -> { where(status: "open") }
  scope :closed, -> { where(status: "closed") }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  # "10", "2.5", "12.75%" => basis points (1000, 250, 1275). nil if unreadable.
  def self.parse_rate(input)
    return 0 if input.blank?
    return input * 100 if input.is_a?(Integer)
    str = input.to_s.strip.delete_suffix("%").strip
    return nil unless str.match?(/\A\d+(\.\d{1,2})?\z/)
    (BigDecimal(str) * 100).to_i
  end

  # Flat interest, rounded half up to the cent (N4).
  def self.interest_for(principal_cents, rate_bps)
    (BigDecimal(principal_cents) * rate_bps / 10_000).round(0, half: :up).to_i
  end

  # L-3 / N21: the APR of the actual schedule. The monthly rate r that
  # discounts the instalments (due 1..n months after payout) back to the
  # amount paid out, times 12, rounded to a whole percent (half up).
  #   10% flat over 12 months ~ 18%; 25% over 4 months ~ 115%; 0% -> 0%.
  # Same bisection as loan_form_controller.js, so the preview matches.
  def self.annual_equivalent_bps(principal_cents, rate_bps, months)
    return 0 if rate_bps.to_i <= 0 || principal_cents.to_i <= 0 || months.to_i < 1
    total = principal_cents + interest_for(principal_cents, rate_bps)
    payments = Loans::Schedule.amounts(total, months)
    value = ->(r) { payments.each_with_index.sum { |cents, i| cents / ((1 + r)**(i + 1)) } }
    lo, hi = 0.0, 2.0 # 100% flat over 1 month is r = 1.0 (1200% a year)
    100.times do
      mid = (lo + hi) / 2
      value.(mid) > principal_cents ? lo = mid : hi = mid
    end
    (((lo + hi) / 2) * 1200).round(half: :up) * 100
  end

  # Legal P1-1: is the schedule's APR above ANNUAL_WARNING_BPS, BEFORE it is
  # rounded to a whole percent (5.4% shows as "about 5%" and still warns)?
  # The APR is above the threshold exactly when the instalments, discounted
  # at the threshold's monthly rate w/12, are worth more than the amount paid
  # out. With 1 + w/12 = n/d that is
  #   sum(c_i * d^(i+1) * n^(m-i-1)) > principal * n^m
  # in whole numbers, so exactly 5.00% does not warn. Same test as
  # loan_form_controller.js#aprExceeds.
  def self.apr_exceeds_warning?(principal_cents, rate_bps, months)
    return false if rate_bps.to_i <= 0 || principal_cents.to_i <= 0 || months.to_i < 1
    payments_exceed_warning?(principal_cents, Loans::Schedule.amounts(principal_cents + interest_for(principal_cents, rate_bps), months))
  end

  # The test above for any monthly payments (payments[i] falls due i + 1
  # months after the money is paid out). A mukando pool loan is ONE payment
  # of the total on its due date (M7, M18): [0, ..., 0, total].
  def self.payments_exceed_warning?(principal_cents, payments)
    return false if principal_cents.to_i <= 0 || payments.empty?
    months = payments.size
    d = 120_000 # 12 months x 10_000 bps
    n = d + ANNUAL_WARNING_BPS
    value = payments.each_with_index.sum { |cents, i| cents * d**(i + 1) * n**(months - i - 1) }
    value > principal_cents * n**months
  end

  # "10%", "2.5%", "12.75%".
  def self.format_rate(bps)
    "#{(BigDecimal(bps) / 100).to_s("F").sub(/\.0\z/, "")}%"
  end

  NO_INTEREST = "0% (no interest)".freeze

  # The rate as people read it: the flat rate with its APR (L-3, N21), or,
  # for an interest-free loan, "0% (no interest)" rather than "about 0% a year".
  def self.rate_line(rate_bps, annual_bps)
    return NO_INTEREST if rate_bps.zero?
    "#{format_rate(rate_bps)}, about #{format_rate(annual_bps)} a year (APR)"
  end

  def personal? = kind == "personal"
  def joint? = kind == "joint"
  def pending? = status == "pending"
  def open? = status == "open"
  def closed? = status == "closed"
  def active? = open? || closed?

  def annual_equivalent_bps = self.class.annual_equivalent_bps(principal_cents, rate_bps, months)
  # Legal P1-3: the legal rate warning is for personal loans only. A joint
  # loan is the household paying itself back, so it shows the APR line alone.
  def high_annual_rate? = personal? && self.class.apr_exceeds_warning?(principal_cents, rate_bps, months)

  # Who asked for it can't approve it, cancel is theirs alone (D2).
  def approver?(user)
    pending? && user.id != requested_by_id && household.memberships.exists?(user_id: user.id)
  end

  # D4: only a member other than the borrower can forgive. A joint loan's
  # borrower is the household, so the member who asked for it can't.
  def forgiver?(user)
    open? && user.id != (personal? ? borrower_id : requested_by_id) && household.memberships.exists?(user_id: user.id)
  end

  def borrower_name = personal? ? borrower.display_name : household.name

  # Who can record a repayment (Loans::Repay): any member for a joint loan;
  # only the borrower, from their own pocket, for a personal one.
  def repayer?(user)
    return false unless open?
    if personal?
      user.id == borrower_id && pocket_id.present? && !borrower.former_member?
    else
      household.memberships.exists?(user_id: user.id)
    end
  end

  def label
    purpose.presence || (personal? ? "Loan to #{borrower.display_name}" : "Household loan")
  end

  def schedule = @schedule ||= Loans::Schedule.new(self)

  def reload(*)
    @schedule = nil
    super
  end

  delegate :paid_cents, :forgiven_cents, :remaining_cents, :next_due, :behind?, :behind_since, to: :schedule

  # R17 / N10: what the household paid itself instead of a lender: whatever
  # was repaid beyond the principal (forgiven money is never counted).
  def interest_paid_cents = [ paid_cents - principal_cents, 0 ].max

  # L-1 (N6): these three are always shown together, in every view and export.
  # Dura charges nothing, so the amount paid to the borrower is the principal.
  def disclosure
    {
      money_lent_cents: principal_cents,
      amount_paid_to_borrower_cents: principal_cents,
      interest_rate_flat_bps: rate_bps,
      annual_equivalent_bps: annual_equivalent_bps,
      high_annual_rate: high_annual_rate?,
      interest_cents: interest_cents,
      total_cents: total_cents,
      months: months
    }
  end

  def disclosure_lines
    [
      [ "Money lent", household.format_money(principal_cents) ],
      [ "Amount paid to borrower", household.format_money(principal_cents) ],
      [ "Interest rate (flat)", self.class.rate_line(rate_bps, annual_equivalent_bps) ]
    ]
  end
end
