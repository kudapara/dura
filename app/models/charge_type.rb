# A kind of extra cost a household meets when it pays for something: a bank
# charge, a platform fee, VAT. The list is the household's own: Dura starts
# it with DEFAULTS and members add to it. Nothing here is tied to
# investments, so other features can put the same list to work.
#
# category sorts costs into four piles for totals (what went on fees, what
# went on tax). An archived type is no longer offered but stays on the
# payments that used it.
class ChargeType < ApplicationRecord
  CATEGORIES = %w[fee tax interest other].freeze
  CATEGORY_LABELS = { "fee" => "Fee", "tax" => "Tax", "interest" => "Interest", "other" => "Other" }.freeze
  CATEGORY_PLURALS = { "fee" => "Fees", "tax" => "Taxes", "interest" => "Interest", "other" => "Other costs" }.freeze
  NAME_LENGTH = 40
  DEFAULTS = [
    [ "Bank charge", "fee" ], [ "Platform fee", "fee" ], [ "Legal fees", "fee" ],
    [ "Tax", "tax" ], [ "VAT", "tax" ], [ "Capital gains tax", "tax" ],
    [ "Interest", "interest" ], [ "Insurance", "other" ]
  ].freeze

  belongs_to :household

  normalizes :name, with: ->(n) { n.to_s.squish }

  validates :name, presence: true, length: { maximum: NAME_LENGTH },
    uniqueness: { scope: :household_id, case_sensitive: false, message: "is already on the list" }
  validates :category, inclusion: { in: CATEGORIES }

  scope :active, -> { where(archived_at: nil) }
  scope :ordered, -> { order(:position, :id) }

  # The defaults come first, whichever way the first type arrives (insert_all
  # in .for skips callbacks, so this does not recurse).
  before_validation -> { ChargeType.for(household) if household }, on: :create
  before_create :assign_position

  def archived? = archived_at.present?
  def category_label = CATEGORY_LABELS.fetch(category)

  # The household's list, started with DEFAULTS the first time anyone needs
  # it. Safe to call twice at once: the unique index turns the loser's insert
  # into a no-op.
  def self.for(household)
    unless household.charge_types.exists?
      now = Time.current
      rows = DEFAULTS.each_with_index.map do |(name, category), i|
        { household_id: household.id, name: name, category: category, position: i + 1, created_at: now, updated_at: now }
      end
      insert_all(rows, unique_by: :index_charge_types_on_household_and_name)
    end
    household.charge_types.ordered
  end

  # A type by id or, for a name typed on the form, the one already called
  # that (whatever the capitals) or a new one.
  def self.named(household, name, category: "fee")
    name = name.to_s.squish
    self.for(household).where("lower(name) = ?", name.downcase).first ||
      household.charge_types.create!(name: name, category: CATEGORIES.include?(category) ? category : "fee")
  end

  private
    def assign_position
      self.position = (household.charge_types.maximum(:position) || 0) + 1 if position.to_i.zero?
    end
end
