# Preview at /rails/mailers. Built with unsaved records; nothing is saved.
class MukandoMailerPreview < ActionMailer::Preview
  def invite
    group = Mukando::Group.new(name: "Chitungwiza savings club")
    member = Mukando::Member.new(group: group, user: User.order(:id).first, position: 1)
    MukandoMailer.invite(Mukando::Invite.new(group: group, invited_by_member: member, email: "chipo@example.com", token: "preview-token"))
  end
end
