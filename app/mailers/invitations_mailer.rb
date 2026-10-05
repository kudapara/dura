class InvitationsMailer < ApplicationMailer
  def invite(invitation)
    @invitation = invitation
    @inviter = invitation.invited_by.display_name
    mail to: invitation.email, subject: "#{@inviter} invited you to #{invitation.household.name}'s kitchen table"
  end
end
