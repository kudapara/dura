module Api
  module V1
    # Handing the book over (M12): the keeper offers the role to another
    # member; it passes only when she accepts.
    #
    #   POST mukando/groups/:id/keeper           keeper: offer { member_id }
    #   POST mukando/groups/:id/keeper/accept    the member offered (people only)
    #   POST mukando/groups/:id/keeper/decline   the member offered says no, or
    #                                            the keeper withdraws the offer
    class MukandoKeepersController < MukandoController
      before_action :set_group

      def create
        ::Mukando::OfferKeeper.call(group: group, user: Current.user, member_id: id_param(:member_id))
        render_keeper(status: :created)
      end

      def accept = answer(true)
      def decline = answer(false)

      private
        def answer(accept)
          ::Mukando::AnswerKeeperOffer.call(group: group, user: Current.user, accept: accept)
          render_keeper
        end

        def render_keeper(status: :ok)
          group.reload
          s = Api::MukandoSerializer.new(group, me)
          render_data({ keeper: s.member(group.keeper), keeper_offer: s.member(group.keeper_offer),
                        you: { member_id: me.id, keeper: group.keeper_member_id == me.id } }, status: status)
        end
    end
  end
end
