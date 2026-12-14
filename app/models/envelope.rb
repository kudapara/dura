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

  after_update_commit -> { household.broadcast_table_refresh }, if: :saved_change_to_envelope_group_id?

  scope :active, -> { where(archived_at: nil) }
  scope :ordered, -> { order(:position, :id) }
  scope :spendable, -> { active.where(kind: "envelope") }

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

    def assign_position
      self.position = (household.envelopes.maximum(:position) || -1) + 1 if position.to_i.zero?
    end
end
