class CoachesController < ApplicationController
  def show
    @messages = CoachMessage.where(household: Current.household, user: Current.user).order(created_at: :desc, id: :desc)
      .limit(Rails.configuration.x.coach.history_size).to_a.reverse
    @configured = Coach.configured?
    @ai_allowed = AiGate.allowed?(household: Current.household, user: Current.user)
  end
end
