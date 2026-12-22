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
        Notifications.publish(:goal_reached, subject: m, household: household, actor: tipped_by(household, envelope)) if m.threshold == 100
        message = if m.threshold == 100
          "Goal reached. #{envelope.piggy? ? "The piggy bank is full." : "#{envelope.name} is full."}"
        else
          "#{m.threshold}% of the way to #{envelope.goal_name.presence || "your goal"}"
        end
        Turbo::StreamsChannel.broadcast_action_to(*stream, action: "milestone_reached",
          attributes: { "data-threshold": m.threshold, "data-message": message })
      end
    end

    private
      # Whoever recorded the entry that filled it, if one just did: they saw
      # it happen and are not told.
      def tipped_by(household, envelope)
        entry = household.entries_touching(envelope).live.where(created_at: 10.minutes.ago..).order(:id).last
        entry && User.find_by(id: entry.created_by_id)
      end
  end
end
