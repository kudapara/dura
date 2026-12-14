class PiggiesController < ApplicationController
  before_action :set_piggy

  def show
    @snapshot = Ledger::Snapshot.new(Current.household)
    @entries = Current.household.entries_touching(@piggy).live.includes(:postings, :spend, :created_by, cash_in: :funding_source, receipts_attachments: :blob)
      .newest_first.limit(10)
    @envelopes = Current.household.envelopes.index_by(&:id)
  end

  def feed
    @snapshot = Ledger::Snapshot.new(Current.household)
    @sources = @snapshot.spendable
  end

  def edit
  end

  # Changing the goal resets milestones and restarts the plan line (Goals::Set).
  def update
    goal = Goals::Set.call(@piggy,
      name: params.dig(:piggy, :goal_name),
      target_cents: Money.parse(params.dig(:piggy, :goal)) || 0,
      due_on: params.dig(:piggy, :goal_due_on))
    if goal.errors.empty?
      Gamification::EvaluateJob.perform_later(Current.household.id)
      redirect_to root_path, notice: "Savings goal saved."
    else
      @error = goal.errors.full_messages.to_sentence
      render :edit, status: :unprocessable_entity
    end
  end

  private
    def set_piggy
      @piggy = Current.household.envelopes.find_by!(kind: "piggy")
    end
end
