module Mukando
  # R19 / R50 / D-3: the keeper invites by email. The invite stores the email
  # and nothing else; inviting the same address again renews it (new link,
  # another 30 days). The invite email itself is sent by the web slice.
  class InviteMember < Base
    attr_reader :group, :user

    def initialize(group:, user:, email:)
      @group, @user, @email = group, user, email
    end

    private
      def perform
        keeper!
        raise Error, "#{group.name} already has #{Group::MAX_MEMBERS} members." if group.full?
        email = @email.to_s.strip.downcase
        if group.active_members.joins(:user).exists?(users: { email_address: email })
          raise Error, "That person is already in #{group.name}."
        end
        group.invites.where(email: email).delete_all
        invite = group.invites.new(email: email, invited_by_member: actor)
        raise Error, "Enter a valid email address." unless invite.save
        invite
      end
  end
end
