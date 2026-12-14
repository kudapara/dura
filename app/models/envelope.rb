class Envelope < ApplicationRecord
  KINDS = %w[envelope piggy].freeze
  # The ten envelope colours (docs/brand/BRAND.md), stored by key. Colour is
  # identification, not decoration: a dot beside the name, the 3 px bar, a
  # chart series. CSS maps a key to its light and dark value
  # ([data-env-color] in tokens.css); HEX is the light value, for places
  # without CSS variables (email, the share card, API clients).
  HEX = {
    "amber" => "#C7880A", "blue" => "#3B82D6", "rose" => "#C2557A", "teal" => "#2FA58E", "plum" => "#8B62C9",
    "green" => "#4A9E57", "clay" => "#CC6A3D", "olive" => "#8A963A", "slate" => "#7A8799", "ink" => "#33415A"
  }.freeze
  # New envelopes take these in turn.
  COLORS = HEX.keys.freeze
  PIGGY_COLOR = "rose".freeze
  # Prototype presets: name, emoji, monthly budget (whole currency units).
  PRESETS = [
    [ "Groceries", "🛒", 120 ], [ "Transport", "🚌", 60 ], [ "Gas", "🔥", 25 ],
    [ "Airtime & data", "📶", 30 ], [ "School", "🎒", 50 ], [ "Fun money", "🎉", 40 ]
  ].freeze

  belongs_to :household
  # At most one group, always one of this household's (BRIEF R5/R8; the DB
  # enforces the household match too). Archiving keeps the group.
  belongs_to :envelope_group, optional: true
  # Who keeps it: a label and a filter on the table, never a privacy line.
  # Every member still sees it and may spend from it. nil is "everyone's".
  belongs_to :owner, class_name: "User", optional: true

  normalizes :name, with: ->(n) { n.to_s.strip }
  normalizes :emoji, with: ->(e) { e.to_s.strip }
  # API clients may still send a hex colour: take the nearest of the ten.
  normalizes :color, with: ->(c) { Envelope.color_key(c) }

  validates :name, presence: true, length: { maximum: 40 }
  validates :emoji, length: { maximum: 8 }
  validates :kind, inclusion: { in: KINDS }
  validates :color, inclusion: { in: COLORS }
  validates :monthly_budget_cents, :goal_cents, numericality: { greater_than_or_equal_to: 0, only_integer: true }
  validates :goal_name, length: { maximum: 60 }
  validate :due_date_needs_a_target
  validate :group_in_household
  validate :owner_in_household
  validate :currency_known
  validate :currency_unchanged_once_used, on: :update

  before_validation -> { self.currency_code = household&.currency_code if currency_code.blank? }

  # A new group or keeper changes where the card sits in each viewer's table
  # (groups, member filter), so open tables re-render themselves.
  after_update_commit -> { household.broadcast_table_refresh }, if: -> { saved_change_to_envelope_group_id? || saved_change_to_owner_id? }

  scope :active, -> { where(archived_at: nil) }
  scope :ordered, -> { order(:position, :id) }
  scope :spendable, -> { active.where(kind: "envelope") }
  scope :owned_by, ->(user_id) { where(owner_id: user_id) }

  before_create :assign_position

  def piggy? = kind == "piggy"
  def archived? = archived_at.present?
  def budget? = monthly_budget_cents.positive?
  # One savings goal per envelope (piggy included); Goals::Progress does the maths.
  def goal? = goal_cents.positive?

  # The envelope's name as it appears in lists and menus. Emoji are no longer
  # shown in the interface (the colour dot identifies an envelope).
  def label = name

  def color_hex = HEX.fetch(color, HEX["slate"])

  # "amber" stays "amber"; "#CDA772" (or any hex) becomes the nearest key, by
  # distance in OKLab. Anything else is left for the validation to reject.
  def self.color_key(value)
    value = value.to_s.strip.downcase
    return value if HEX.key?(value)
    return value unless value.match?(/\A#\h{6}\z/)
    target = oklab(value)
    HEX.min_by { |_, hex| oklab(hex).zip(target).sum { |a, b| (a - b)**2 } }.first
  end

  def self.oklab(hex)
    r, g, b = hex.delete("#").scan(/../).map { |c| c.to_i(16) / 255.0 }.map { |c| c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055)**2.4 }
    l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    [ 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
      1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
      0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s ]
  end

  def archive!
    raise Ledger::Error, "Empty it first: move its cash to another envelope." unless balance_cents.zero?
    raise Ledger::Error, "The piggy bank can't be archived." if piggy?
    if Ious::Calculator.new(household).call.any? { |iou| [ iou.debtor_id, iou.creditor_id ].include?(id) }
      raise Ledger::Error, "Settle or forgive what it owes or is owed first."
    end
    update!(archived_at: Time.current)
  end

  def account_key = id.to_s

  # R1/R5: the one currency this envelope holds.
  def currency = household.currency_for(currency_code)
  def home_currency? = currency_code.blank? || currency_code == household.currency_code
  def money(cents = balance_cents) = Money.new(cents.to_i, currency)
  def format_money(cents = balance_cents) = household.format_money(cents, currency_code)

  private
    def due_date_needs_a_target
      errors.add(:goal_due_on, "needs a target amount") if goal_due_on.present? && !goal?
    end

    def group_in_household
      return if envelope_group_id.nil?
      if piggy?
        errors.add(:envelope_group, "can't hold the piggy bank")
      elsif envelope_group.nil? || envelope_group.household_id != household_id
        errors.add(:envelope_group, "must be one of this household's groups")
      end
    end

    def owner_in_household
      return if owner_id.nil?
      if piggy?
        errors.add(:owner, "can't be set on the piggy bank: it is everyone's")
      elsif !household.memberships.exists?(user_id: owner_id)
        errors.add(:owner, "must be a member of this household")
      end
    end

    def currency_known
      return if currency_code == household&.currency_code
      errors.add(:currency_code, "isn't a currency Dura knows") unless Money::Currency.known?(currency_code)
      # K5 / D7: the piggy holds the home currency; foreign cash is changed first.
      errors.add(:currency_code, "of the piggy bank is the household's own") if piggy?
    end

    # The postings already in it are in its currency: changing it would
    # relabel history (the envelopes_currency_change trigger refuses too).
    def currency_unchanged_once_used
      return unless currency_code_changed?
      if household.postings.where(account_type: "Envelope", account_id: id.to_s).exists?
        errors.add(:currency_code, "can't change once the envelope has been used")
      end
    end

    def assign_position
      self.position = (household.envelopes.maximum(:position) || -1) + 1 if position.to_i.zero?
    end
end
