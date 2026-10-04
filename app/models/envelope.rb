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

  normalizes :name, with: ->(n) { n.to_s.strip }
  normalizes :emoji, with: ->(e) { e.to_s.strip }

  validates :name, presence: true, length: { maximum: 40 }
  validates :emoji, length: { maximum: 8 }
  validates :kind, inclusion: { in: KINDS }
  validates :color, format: { with: /\A#\h{6}\z/ }
  validates :monthly_budget_cents, :goal_cents, numericality: { greater_than_or_equal_to: 0, only_integer: true }

  scope :active, -> { where(archived_at: nil) }
  scope :ordered, -> { order(:position, :id) }
  scope :spendable, -> { active.where(kind: "envelope") }

  before_create :assign_position

  def piggy? = kind == "piggy"
  def archived? = archived_at.present?
  def budget? = monthly_budget_cents.positive?

  def label
    [ piggy? ? "🐷" : emoji.presence, name ].compact.join(" ")
  end

  def archive!
    raise Ledger::Error, "Empty it first: move its cash to another envelope." unless balance_cents.zero?
    raise Ledger::Error, "The piggy bank can't be archived." if piggy?
    update!(archived_at: Time.current)
  end

  def account_key = id.to_s

  private
    def assign_position
      self.position = (household.envelopes.maximum(:position) || -1) + 1 if position.to_i.zero?
    end
end
