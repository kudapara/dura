# The payout order and turn swaps (R25, R39, M6): each member's month, who
# has paid each month, and swaps two members agree to. People only: no agent
# approves a swap (M15).
module Mukando
  class RotationsController < BaseController
    before_action :set_group

    def show
      @cycle = group.open_cycle
      return unless @cycle
      @cycle_book = group.book.cycle(@cycle)
      @months = @cycle_book.months
      @swaps = @cycle.swaps.pending.includes(asked_by_member: :user, with_member: :user).order(:id).to_a
      @others = @cycle_book.participants.select(&:active?).reject { it.id == me.id }
      @in_cycle = @cycle.participant?(me)
    end
  end
end
