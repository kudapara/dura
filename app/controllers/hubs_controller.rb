# The two navigation hubs (NavigationHelper): Plan (what is coming) and Money
# (what happened). Each is a page of labelled rows, one per feature, with the
# one figure that tells you whether to open it. Read-only.
class HubsController < ApplicationController
  def plan
    @bills = Bills::Month.new(Current.household).prepare!
    @plan = Planning::Month.new(Current.household).prepare!
    @lists = Current.household.grocery_lists.active.ordered.to_a
    @open_items = GroceryItem.where(grocery_list_id: @lists.map(&:id)).open.count
    @debts = Current.household.debts.active.to_a
  end

  def money
    @snapshot = Ledger::Snapshot.new(Current.household)
    @spent_cents = @snapshot.spent_by_envelope.values.sum
    @last_entry = Current.household.entries.not_voided.where(reversed_entry_id: nil).newest_first.first
    @loans = Current.household.loans? ? Current.household.loans.where(status: %w[open pending]).to_a : []
    @sources = Current.household.funding_sources.active.to_a
    @investments = Current.household.investments.active.ordered.to_a
    # Paid toward each, never a sum across currencies.
    @invested = @investments.group_by(&:currency_code).transform_values { |list| list.sum { it.summary.paid_cents } }
    @products = Current.household.products.count
    @mukando_groups = Mukando::Member.active.where(user_id: Current.user.id).count
    @mukando_waiting = Mukando::Notices.count_for(Current.user)
  end
end
