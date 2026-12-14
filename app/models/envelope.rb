class Envelope < ApplicationRecord
  KINDS = %w[envelope piggy].freeze
  COLORS = %w[#CDA772 #E2B46B #B9C98E #9EC1C6 #D9A3A0 #C7B2D6 #E6D3A3 #A9B8A0].freeze
  PIGGY_COLOR = "#F2A7B5".freeze
  TILTS = [ -2.5, 1.8, -1, 2.6, -1.8, 1.2 ].freeze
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

  validates :name, presence: true, length: { maximum: 40 }
  validates :emoji, length: { maximum: 8 }
  validates :kind, inclusion: { in: KINDS }
  validates :color, format: { with: /\A#\h{6}\z/ }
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

  def label
    [ piggy? ? "🐷" : emoji.presence, name ].compact.join(" ")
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

<<<<<<< HEAD
    def owner_in_household
      return if owner_id.nil?
      if piggy?
        errors.add(:owner, "can't be set on the piggy bank: it is everyone's")
      elsif !household.memberships.exists?(user_id: owner_id)
        errors.add(:owner, "must be a member of this household")
=======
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
>>>>>>> 6868336 (Give every envelope and posting a currency; balance per currency)
      end
    end

    def assign_position
      self.position = (household.envelopes.maximum(:position) || -1) + 1 if position.to_i.zero?
    end
end
