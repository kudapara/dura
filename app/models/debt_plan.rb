# The payoff planner's remembered choices for a household: which debt goes
# first and how much extra goes to debt each month. A preference, not money.
class DebtPlan < ApplicationRecord
  STRATEGIES = %w[highest_interest smallest_balance].freeze
  STRATEGY_LABELS = { "highest_interest" => "Highest interest first", "smallest_balance" => "Smallest balance first" }.freeze
  MAX_EXTRA_CENTS = 100_000_000 # a million a month

  belongs_to :household

  validates :strategy, inclusion: { in: STRATEGIES }
  validates :extra_cents, numericality: { only_integer: true, in: 0..MAX_EXTRA_CENTS }

  def self.for(household) = household.debt_plan || household.build_debt_plan

  def strategy_label = STRATEGY_LABELS.fetch(strategy)
end
