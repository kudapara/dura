# Expected income, the month's plan figure, and the payday split helper.
module PlanningHelper
  # "Left after commitments" is a PLAN, never a balance: label it every time.
  def plan_label = "Left after commitments"

  def plan_money(cents) = Current.household.format_money(cents)
end
