module Gamification
  class EvaluateJob < ApplicationJob
    queue_as :default
    discard_on ActiveRecord::RecordNotFound

    def perform(household_id)
      household = Household.find(household_id)
      result = Evaluator.new(household).call
      return if result.stamps.empty? && result.milestones.empty?

      stream = [ household, :ledger ]
      Turbo::StreamsChannel.broadcast_replace_to(*stream, target: "stamps", partial: "tables/stamps",
        locals: { household: household, snapshot: Ledger::Snapshot.new(household) })
      result.stamps.each do |stamp|
        Turbo::StreamsChannel.broadcast_action_to(*stream, action: "stamp_awarded",
          attributes: { "data-emoji": stamp.emoji, "data-name": stamp.name })
      end
      result.milestones.each do |m|
        envelope = m.envelope
        mark = envelope.piggy? ? "🐷" : "🎯"
        message = if m.threshold == 100
          "#{mark} Goal reached! #{envelope.piggy? ? "The pig is full." : "#{envelope.name} is full."}"
        else
          "#{mark} #{m.threshold}% of the way to #{envelope.goal_name.presence || "your goal"}"
        end
        Turbo::StreamsChannel.broadcast_action_to(*stream, action: "milestone_reached",
          attributes: { "data-threshold": m.threshold, "data-message": message })
      end
    end
  end
end
