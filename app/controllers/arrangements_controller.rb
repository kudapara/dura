# Saves the household's envelope order: the whole list in one request
# (BRIEF R10). Household-scoped like every table controller, so only members
# of Current.household get here, and ids resolve through it.
class ArrangementsController < ApplicationController
  def update
    Envelopes::Arrange.call(household: Current.household, envelope_ids: params.fetch(:envelope_ids, nil))
    redirect_to root_path, notice: "Saved the order.", status: :see_other
  rescue Envelopes::Arrange::Stale => e
    redirect_to settings_path(anchor: "envelopes"), alert: e.message, status: :see_other
  rescue Envelopes::Arrange::Invalid
    head :unprocessable_entity
  end
end
