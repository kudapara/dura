class MembershipsController < ApplicationController
  before_action :forbid_in_pocket!
  before_action :set_membership, only: %i[destroy transfer]

  def index
    @memberships = Current.household.memberships.includes(:user).order(:id)
    @invitations = Current.household.invitations.pending.order(:created_at)
  end

  # Owners remove members; anyone may leave. A household always keeps an owner.
  def destroy
    leaving = @membership.user == Current.user
    return head(:forbidden) unless leaving || Current.membership.owner?
    if @membership.owner? && Current.household.memberships.owners.count == 1
      return redirect_to memberships_path, alert: "Transfer ownership before leaving.", status: :see_other
    end
    @membership.destroy!
    Notifications.publish(:member_removed, subject: Current.household, household: Current.household, actor: Current.user,
      params: { user_id: @membership.user_id, left: leaving, at: Time.current.to_i.to_s })
    SecurityMailer.removed(@membership.user, Current.household).deliver_later unless leaving
    if leaving
      session.delete(:household_id)
      redirect_to root_path, notice: "You left #{Current.household.name}.", status: :see_other
    else
      redirect_to memberships_path, notice: "#{@membership.user.display_name} removed.", status: :see_other
    end
  end

  def transfer
    return head(:forbidden) unless Current.membership.owner?
    Membership.transaction do
      @membership.update!(role: "owner")
      Current.membership.update!(role: "member") unless @membership == Current.membership
    end
    Notifications.publish(:ownership_moved, subject: @membership, household: Current.household, actor: Current.user,
      params: { at: Time.current.to_i.to_s })
    redirect_to memberships_path, notice: "#{@membership.user.display_name} is now the owner."
  end

  private
    def set_membership
      @membership = Current.household.memberships.find(params[:id])
    end
end
