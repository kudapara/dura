class TablesController < ApplicationController
  # The root URL is the household table for members and the landing page for everyone else.
  allow_unauthenticated_access only: :show
  before_action :render_landing, only: :show

  def show
    @snapshot = Ledger::Snapshot.new(Current.household)
    @insight = Current.household.insights.visible.first
    @memberships = Current.user.memberships.includes(:household).to_a
  end

  private
    def render_landing
      render "landing/show", layout: "landing" unless authenticated?
    end
end
