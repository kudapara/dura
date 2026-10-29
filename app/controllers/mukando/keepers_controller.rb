# Handing the keeper role over (M12): the keeper offers it to another
# member; it passes only when she accepts. The keeper can withdraw the
# offer. A keeper must do this before closing her account (Users::Closure).
#
#   GET   keeper          who keeps the book, the offer waiting, the form
#   POST  keeper          OfferKeeper (member_id)
#   PATCH keeper          AnswerKeeperOffer (accept=1 / accept=0)
module Mukando
  class KeepersController < BaseController
    before_action :set_group

    def show
      @keeper = group.keeper_member_id == me.id
      @offer = group.keeper_offer
      @others = group.active_members.includes(:user).reject { it.id == me.id }
    end

    def create
      OfferKeeper.call(group: group, user: Current.user, member_id: params[:member_id])
      name = group.reload.keeper_offer.display_name
      redirect_to mukando_group_keeper_path(group), status: :see_other,
        notice: "Offered the book to #{name}. You stay the keeper until she accepts."
    end

    def update
      was_offered = group.keeper_offer_member_id == me.id
      accepting = params[:accept] == "1"
      AnswerKeeperOffer.call(group: group, user: Current.user, accept: accepting)
      notice = if was_offered && accepting then "You keep the book for #{group.name} now."
      elsif was_offered then "You said no. #{group.keeper.display_name} still keeps the book."
      else "Offer withdrawn. You still keep the book."
      end
      redirect_to mukando_group_path(group), notice: notice, status: :see_other
    end
  end
end
