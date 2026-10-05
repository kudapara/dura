class TablesController < ApplicationController
  def show
    @snapshot = Ledger::Snapshot.new(Current.household)
    @insight = Current.household.insights.visible.first
    @memberships = Current.user.memberships.includes(:household).to_a
  end
end
