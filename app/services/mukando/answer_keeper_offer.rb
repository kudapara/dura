module Mukando
  # M12: the member offered the keeper role accepts (and becomes keeper) or
  # declines; the keeper can withdraw the offer.
  class AnswerKeeperOffer < Base
    attr_reader :group, :user

    def initialize(group:, user:, accept:)
      @group, @user, @accept = group, user, ActiveModel::Type::Boolean.new.cast(accept)
    end

    private
      def perform
        offer = group.keeper_offer or raise Error, "There's no keeper offer waiting."
        withdrawing = group.keeper_member_id == actor.id
        raise Error, "This offer isn't yours to answer." unless offer.id == actor.id || withdrawing
        if @accept && !withdrawing
          group.update!(keeper: actor, keeper_offer: nil, keeper_offered_at: nil)
        else
          group.update!(keeper_offer: nil, keeper_offered_at: nil)
        end
        group
      end
  end
end
