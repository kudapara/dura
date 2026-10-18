class JoinCodesController < ApplicationController
  before_action :forbid_in_pocket!
  before_action :require_owner!

  def create
    Current.household.regenerate_join_code!
    redirect_to memberships_path
  end
end
