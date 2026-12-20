class Household < ApplicationRecord
  CURRENCY_SYMBOLS = %w[$ R ZiG £ € P].freeze

  # Tenant data. Rows are deleted by ON DELETE CASCADE foreign keys when the
  # household is hard-deleted (Households::DestroyJob purges blobs first).
  has_many :memberships
  has_many :users, through: :memberships
  has_many :invitations
  has_many :envelopes
  has_many :envelope_groups
  has_many :funding_sources
  has_many :entries
  has_many :postings
  has_many :cash_ins
  has_many :spends
  has_many :write_offs
  has_many :exchanges
  has_many :cash_counts
  has_many :stamps
  has_many :piggy_milestones
  has_many :coach_messages
  has_many :insights
  has_many :receipt_scans
  has_many :weekly_digests
  has_many :loans
  has_many :bills
  has_many :bill_occurrences
  has_many :bill_payments
  has_many :expected_incomes
  has_many :expected_income_occurrences
  has_many :debts
  has_many :debt_events
  has_one :debt_plan
  has_many :investments
  has_many :investment_payments
  has_many :charge_types
  has_many :grocery_lists
  has_many :grocery_items
  has_many :products
  has_many :purchase_lines
  has_many :product_aliases
  has_many :bill_suggestion_dismissals

  # A private pocket is a solo household owned by one user (an allowance book,
  # say). Same tenancy as any household, but nobody else can join it and it
  # never shows in the switcher or as the landing table.
  belongs_to :pocket_owner, class_name: "User", optional: true

  normalizes :name, with: ->(n) { n.to_s.strip }

  validates :name, presence: true, length: { maximum: 60 }
  validates :currency_code, presence: true, length: { is: 3 }
  validates :currency_symbol, presence: true, length: { maximum: 4 }
  validates :month_start_day, inclusion: { in: 1..28 }
  validate :time_zone_exists

  scope :real, -> { where(demo: false) }
  scope :shared, -> { where(pocket_owner_id: nil) }

  POCKET_NAME = "Private".freeze

  def pocket? = pocket_owner_id.present?

  # Allowances are paid from a real shared household only: never from a
  # pocket, and never from the sample household (its money isn't real).
  def allowances? = !pocket? && !demo?

  # Loans come from the one piggy of a real shared household (N5).
  def loans? = !pocket? && !demo?

  # Entries that moved cash in or out of the envelope, or were budgeted to it
  # (a spend paid with another envelope's cash still counts against its budget).
  def entries_touching(envelope)
    entries.where(id: postings.where(account_type: "Envelope", account_id: envelope.id.to_s).select(:entry_id))
      .or(entries.where(id: spends.where(budget_envelope_id: envelope.id).select(:entry_id)))
  end

  def piggy
    envelopes.find_by(kind: "piggy")
  end

  # Order and grouping changes (BRIEF R11): every open table re-renders itself
  # in its viewer's own style via a Turbo page refresh, never pushed table HTML.
  # Sent once the outermost transaction commits; nothing is sent on rollback.
  def broadcast_table_refresh
    household = self
    ActiveRecord.after_all_transactions_commit do
      Turbo::StreamsChannel.broadcast_refresh_to(household, :ledger)
    end
  end

  def zone
    ActiveSupport::TimeZone[time_zone] || ActiveSupport::TimeZone["UTC"]
  end

  def today
    Time.current.in_time_zone(zone).to_date
  end

  # A "month" starts on month_start_day in the household time zone (PRD F9).
  def month_range(at = Time.current)
    local = at.in_time_zone(zone).to_date
    start_date = local.day >= month_start_day ? local.change(day: month_start_day) : local.prev_month.change(day: month_start_day)
    starts = zone.local(start_date.year, start_date.month, start_date.day)
    starts...(starts + 1.month)
  end

  def owner?(user)
    memberships.exists?(user: user, role: "owner")
  end

  def member_names
    users.order(:id).map(&:display_name)
  end

  # The home (reporting) currency (multi-currency design D2). Its symbol is
  # the one the household chose, so a home-currency amount reads exactly as it
  # always has; any other currency uses the registry's symbol.
  def currency
    Money::Currency.find(currency_code) || Money::Currency.fetch("USD")
  end

  def currency_for(code) = code.blank? || code == currency_code ? currency : Money::Currency.fetch(code)

  def symbol_for(code)
    code.blank? || code == currency_code ? currency_symbol : Money::Currency.fetch(code).symbol
  end

  # The currencies the household's open envelopes hold, home first. One
  # entry for a single-currency household: every screen then reads as before.
  def currency_codes
    codes = envelopes.active.distinct.pluck(:currency_code)
    ([ currency_code ] & codes) + (codes - [ currency_code ]).sort
  end

  def multi_currency? = envelopes.active.where.not(currency_code: currency_code).exists?

  def money(cents, code = currency_code) = Money.new(cents.to_i, currency_for(code))

  def format_money(cents, code = nil)
    Money.format(cents, symbol: symbol_for(code), minor_units: currency_for(code).minor_units)
  end

  JOIN_CODE_ALPHABET = %w[A C D E F G H J K L M N P Q R T U V W X Y 3 4 6 7 9].freeze

  def regenerate_join_code!
    raise ActiveRecord::RecordNotFound, "a private pocket has no join code" if pocket?
    loop do
      code = Array.new(6) { JOIN_CODE_ALPHABET.sample(random: SecureRandom) }.join
      next if Household.exists?(join_code: code)
      update!(join_code: code, join_code_expires_at: 24.hours.from_now)
      return code
    end
  end

  def join_code_active?
    join_code.present? && join_code_expires_at&.future?
  end

  def self.find_by_active_join_code(code)
    where(join_code: code.to_s.strip.upcase).where("join_code_expires_at > ?", Time.current).first
  end

  private
    def time_zone_exists
      errors.add(:time_zone, "is not a known time zone") unless ActiveSupport::TimeZone[time_zone.to_s]
    end
end
