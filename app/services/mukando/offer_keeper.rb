module Mukando
  # M12: the keeper offers her role to another member; it passes only when
  # that member accepts. A new offer replaces an old one.
  class OfferKeeper < Base
    attr_reader :group, :user

    def initialize(group:, user:, member_id:)
      @group, @user, @member_id = group, user, member_id
    end

    private
      def perform
        keeper!
        member = active_member!(@member_id)
        raise Error, "You're already the keeper." if member.id == actor.id
        group.update!(keeper_offer: member, keeper_offered_at: Time.current)
        tell(:mukando_keeper_offered, group, offered_at: group.keeper_offered_at.to_i.to_s)
        group
      end
  end
end
