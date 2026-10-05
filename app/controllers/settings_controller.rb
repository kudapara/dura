class SettingsController < ApplicationController
  def show
    @envelopes = Current.household.envelopes.spendable.ordered
    @archived = Current.household.envelopes.where.not(archived_at: nil).ordered
  end
end
