module Api
  module V1
    # Turn swaps (R39, M6): one member asks, the other agrees; the asker can
    # cancel while it waits.
    #
    #   POST mukando/groups/:id/swaps               { with_member_id }
    #   POST mukando/groups/:id/swaps/:sid/accept   the member asked (people only)
    #   POST mukando/groups/:id/swaps/:sid/decline  the member asked
    #   POST mukando/groups/:id/swaps/:sid/cancel   the member who asked
    #
    # People only (M15): an agent never accepts a swap on its own initiative.
    class MukandoSwapsController < MukandoController
      before_action :set_group
      before_action :set_swap, except: :create

      def create
        swap = ::Mukando::AskSwap.call(group: group, user: Current.user, with_member_id: id_param(:with_member_id))
        render_data(serializer.swap(swap), status: :created)
      end

      def accept = answer("accepted")
      def decline = answer("declined")
      def cancel = answer("cancelled")

      private
        def set_swap
          cycle = group.open_cycle or raise ::Mukando::Error, "#{group.name} has no cycle running."
          @swap = cycle.swaps.find(params[:id])
        end

        def answer(status)
          ::Mukando::AnswerSwap.call(swap: @swap, user: Current.user, answer: status)
          render_data(serializer.swap(@swap.reload))
        end
    end
  end
end
