class PiggiesController < ApplicationController
  before_action :set_piggy

  def show
    @snapshot = Ledger::Snapshot.new(Current.household)
  end

  def feed
    @snapshot = Ledger::Snapshot.new(Current.household)
    @sources = @snapshot.spendable
  end

  def edit
  end

  # Changing the goal resets milestones (PRD F10).
  def update
    goal = Money.parse(params.dig(:piggy, :goal)) || 0
    Envelope.transaction do
      Current.household.piggy_milestones.where(envelope: @piggy).delete_all if goal != @piggy.goal_cents
      @piggy.update!(goal_name: params.dig(:piggy, :goal_name).to_s.strip.presence, goal_cents: goal)
    end
    Gamification::EvaluateJob.perform_later(Current.household.id)
    redirect_to root_path, notice: "Savings goal saved."
  rescue ActiveRecord::RecordInvalid => e
    @error = e.record.errors.full_messages.to_sentence
    render :edit, status: :unprocessable_entity
  end

  private
    def set_piggy
      @piggy = Current.household.envelopes.find_by!(kind: "piggy")
    end
end
