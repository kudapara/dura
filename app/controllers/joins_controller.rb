# Join a household with a 6-character code shared in person (PRD §4.4).
class JoinsController < ApplicationController
  skip_household
  rate_limit to: 10, within: 10.minutes, only: :create, with: -> { redirect_to new_join_path, alert: "Too many tries. Wait a few minutes." }

  def new
  end

  def create
    household = Household.real.shared.find_by_active_join_code(params[:code])
    if household
      household.memberships.find_or_create_by!(user: Current.user) { |m| m.role = "member" }
      switch_household!(household)
      redirect_to root_path, notice: "You've joined #{household.name}."
    else
      flash.now[:alert] = "That code isn't valid or has expired."
      render :new, status: :unprocessable_entity
    end
  end
end
