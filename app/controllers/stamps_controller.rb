# The household's stamps (achievements): what is earned, when, and how to earn
# the rest. The table shows only a one-line hint that links here.
class StampsController < ApplicationController
  def show
    @earned = Current.household.stamps.pluck(:key, :created_at).to_h
    @stamps = Gamification::Stamps::ALL
  end
end
