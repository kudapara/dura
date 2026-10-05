# Settings → "Count everything": walk the envelopes one by one (PRD F7).
class CountEverythingController < ApplicationController
  def show
    @envelopes = Current.household.envelopes.active.ordered.to_a
    @step = params[:step].to_i.clamp(0, @envelopes.size)
    @envelope = @envelopes[@step]
  end
end
