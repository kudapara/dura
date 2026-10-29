# The only mukando email (M14): the invite, in Legal's words (rulings 5.6,
# D-3). The HTML version carries the same words as the text one. No
# tracking pixels: the layout adds the Dura mark and links only.
class MukandoMailer < ApplicationMailer
  def invite(invite)
    @invite = invite
    @group = invite.group
    @inviter = invite.invited_by_member.display_name
    @url = mukando_join_url(invite.token)
    mail to: invite.email, subject: "#{@inviter} invited you to #{@group.name} on Dura"
  end
end
