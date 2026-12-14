# A household's shared shopping list ("Groceries", "Month-end bulk shop").
# A plan, never money: the ledger only changes when the shop is finished and
# Groceries::FinishShop records an ordinary spend through Ledger::RecordSpend.
# Loaded only through Current.household (tenancy), like every tenant record.
class GroceryList < ApplicationRecord
  NAME_LENGTH = 60

  belongs_to :household
  belongs_to :envelope, optional: true
  belongs_to :created_by, class_name: "User"
  has_many :items, class_name: "GroceryItem", dependent: :delete_all

  normalizes :name, with: ->(n) { n.to_s.squish }

  validates :name, presence: true, length: { maximum: NAME_LENGTH }
  validate :envelope_in_household

  scope :active, -> { where(archived_at: nil) }
  scope :ordered, -> { order(:id) }

  def archived? = archived_at.present?

  # Items still on the list (not yet taken into a finished shop).
  def open_items = items.open

  # The household's groceries envelope: named like groceries, else the 🛒
  # envelope. nil when there is none (the list then has no envelope until
  # someone picks one).
  def self.default_envelope(household)
    spendable = household.envelopes.spendable.ordered.to_a
    spendable.find { |e| e.name.match?(/grocer/i) } || spendable.find { |e| e.emoji == "🛒" }
  end

  private
    def envelope_in_household
      return if envelope.nil?
      if envelope.household_id != household_id
        errors.add(:envelope, "must be one of this household's envelopes")
      elsif envelope.piggy?
        errors.add(:envelope, "can't be the piggy bank")
      end
    end
end
