# Asking for and answering a turn swap (R39, M6): one asks, the other
# accepts or declines; the asker can cancel while it waits.
module Mukando
  class SwapsController < BaseController
    before_action :set_group

    def create
      swap = AskSwap.call(group: group, user: Current.user, with_member_id: params[:with_member_id])
      redirect_to mukando_group_rotation_path(group), status: :see_other,
        notice: "Asked #{swap.with_member.display_name} to swap months. Nothing changes until she agrees."
    end

    def update
      cycle = group.open_cycle or raise Error, "#{group.name} has no cycle running."
      swap = cycle.swaps.find(params[:id])
      AnswerSwap.call(swap: swap, user: Current.user, answer: params[:answer])
      notice = case params[:answer]
      when "accepted" then "Swapped: #{swap.asked_by_member.display_name} and #{swap.with_member.display_name} have changed months."
      when "declined" then "You said no to swapping months. Nothing changed."
      else "Swap request cancelled."
      end
      redirect_back_or_to mukando_group_rotation_path(group), notice: notice, status: :see_other
    end
  end
end
