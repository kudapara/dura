# The keeper invites by email (R19, R50, D-3) and can cancel a waiting
# invite (C-4: it is deleted at once). The email (Legal 5.6) is the only
# mukando email (M14).
module Mukando
  class InvitesController < BaseController
    before_action :set_group, :require_keeper!

    def create
      invite = InviteMember.call(group: group, user: Current.user, email: params[:email])
      MukandoMailer.invite(invite).deliver_later
      redirect_to mukando_group_members_path(group), notice: "Invite sent to #{invite.email}. The link works for 30 days.", status: :see_other
    end

    def destroy
      CancelInvite.call(group: group, user: Current.user, invite_id: params[:id])
      redirect_to mukando_group_members_path(group), notice: "Invite cancelled. We deleted it and the email address.", status: :see_other
    end
  end
end
