module Mukando
  # C-4: the keeper cancels an invite that hasn't been accepted; it is
  # deleted at once.
  class CancelInvite < Base
    attr_reader :group, :user

    def initialize(group:, user:, invite_id:)
      @group, @user, @invite_id = group, user, invite_id
    end

    private
      def perform
        keeper!
        group.invites.where(id: @invite_id).delete_all.positive? or raise Error, "That invite has already gone."
      end
  end
end
