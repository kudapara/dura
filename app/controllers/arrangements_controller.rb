# The Arrange page (BRIEF R9-R11): put the household's envelopes in order and
# pick your own table style. The order is saved as the whole list in one
# request. Household-scoped like every table controller, so only members of
# Current.household get here, and ids resolve through it.
class ArrangementsController < ApplicationController
  def show
    @envelopes = Current.household.envelopes.spendable.ordered
  end

  # "Done" submits the list as it stands. Without JavaScript the up/down
  # buttons submit too (`nudge` = "<id>:up|down"): the list is saved with that
  # one step applied and the page comes back, so the fallback still works.
  def update
    ids = params.fetch(:envelope_ids, nil)
    nudge = params[:nudge].to_s.match(/\A(\d+):(up|down)\z/)
    ids = nudged(ids, nudge[1], nudge[2]) if nudge && ids.is_a?(Array)
    Envelopes::Arrange.call(household: Current.household, envelope_ids: ids)
    if nudge
      redirect_to arrangement_path(anchor: "arrange-#{nudge[1]}"), status: :see_other
    else
      redirect_to root_path, notice: "Saved the order.", status: :see_other
    end
  rescue Envelopes::Arrange::Stale => e
    # R10: show the latest order with the message; nothing was written.
    @envelopes = Current.household.envelopes.spendable.ordered
    flash.now[:alert] = e.message
    render :show, status: :conflict
  rescue Envelopes::Arrange::Invalid
    head :unprocessable_entity
  end

  private
    def nudged(ids, id, direction)
      list = ids.map(&:to_s)
      index = list.index(id) or return ids
      other = direction == "up" ? index - 1 : index + 1
      list[index], list[other] = list[other], list[index] if other.between?(0, list.size - 1)
      list
    end
end
