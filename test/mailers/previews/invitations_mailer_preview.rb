# Preview at /rails/mailers. Built from the dev database; nothing is saved.
class InvitationsMailerPreview < ActionMailer::Preview
  def invite
    household = Household.first
    invitation = household.invitations.new(email: "partner@example.com", invited_by: household.users.first, token: "preview-token")
    InvitationsMailer.invite(invitation)
  end
end
