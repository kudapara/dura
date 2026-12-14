# One thing to buy. Who added it, who said "I'll get this" (claimed) and who
# ticked it are always members of the household. done_at moves it off the
# open list once the shop is finished (entry_id: the spend) or cleared.
class GroceryItem < ApplicationRecord
  NAME_LENGTH = 80
  QUANTITY_LENGTH = 40
  ESTIMATE_SOURCES = %w[history member].freeze

  belongs_to :household
  belongs_to :grocery_list
  belongs_to :added_by, class_name: "User"
  belongs_to :claimed_by, class_name: "User", optional: true
  belongs_to :ticked_by, class_name: "User", optional: true
  belongs_to :receipt_scan, optional: true
  belongs_to :entry, optional: true

  normalizes :name, with: ->(n) { n.to_s.squish }
  normalizes :quantity, with: ->(q) { q.to_s.squish.presence }

  validates :name, presence: true, length: { maximum: NAME_LENGTH }
  validates :quantity, length: { maximum: QUANTITY_LENGTH }
  validates :aisle, inclusion: { in: Groceries::Aisles::KEYS }
  validates :estimate_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validates :estimate_source, inclusion: { in: ESTIMATE_SOURCES }, allow_nil: true
  validate :list_in_household

  scope :open, -> { where(done_at: nil) }
  scope :done, -> { where.not(done_at: nil) }
  scope :ticked, -> { where.not(ticked_at: nil) }
  scope :unticked, -> { where(ticked_at: nil) }
  scope :ordered, -> { order(:created_at, :id) }

  def ticked? = ticked_at.present?
  def claimed? = claimed_by_id.present?
  def done? = done_at.present?
  def estimate? = !estimate_cents.nil?
  def from_history? = estimate_source == "history"

  def aisle_label = Groceries::Aisles.label(aisle)

  # The form's estimate field, in currency units ("2.50"); an Integer is
  # already cents (the API). Blank clears it; anything Money.parse can't read
  # is an error, never a silent zero.
  def estimate = estimate_cents && Money.to_input(estimate_cents)
  def estimate=(value)
    if value.to_s.strip.empty?
      self.estimate_cents = nil
      self.estimate_source = nil
    else
      cents = Money.parse(value.is_a?(Integer) ? value : value.to_s)
      @estimate_unreadable = cents.nil?
      self.estimate_cents = cents
      self.estimate_source = cents.nil? ? nil : "member"
    end
  end

  validate { errors.add(:estimate, "must be an amount like 2.50") if @estimate_unreadable }

  private
    def list_in_household
      return if grocery_list.nil? || grocery_list.household_id == household_id
      errors.add(:grocery_list, "must be one of this household's lists")
    end
end
