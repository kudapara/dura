module Coach
  module Proposals
    # "Set a 300 goal for school fees by March" -> Goals::Set on that
    # envelope (one goal per envelope; a new target restarts the milestones).
    class SetGoal < Base
      tool_description "Draft setting or changing a savings goal on an envelope (or the piggy bank). Work out the date from today. Nothing changes until the person confirms the card."
      tool_param :envelope, description: "Name of the envelope that holds the goal (\"piggy\" for the piggy bank)", required: true
      tool_param :target, type: :number, description: "Goal amount in the household currency", required: true
      tool_param :goal_name, description: "What the goal is for, e.g. School fees", required: false
      tool_param :due_on, description: "Target date YYYY-MM-DD, if they gave one", required: false

      attribute :envelope_id, :integer
      attribute :target_cents, :integer
      attribute :goal_name, :string
      attribute :due_on, :date

      validate { check_envelope(:envelope_id, "The envelope") }
      validate { check_amount(:target_cents, "The goal") }
      validates :goal_name, length: { maximum: 60 }
      validate { errors.add(:base, "The goal date has to be after today.") if due_on && due_on <= household.today }

      def self.from_tool(args, household:, user:)
        envelope, error = Lookup.new(household).envelope!(args[:envelope])
        return error if error
        due, error = date_from(args[:due_on], "goal date")
        return error if error

        new(household: household, user: user, envelope_id: envelope.id, target_cents: cents_from(args[:target]),
          goal_name: args[:goal_name].to_s.squish.presence, due_on: due)
      end

      def summary
        "Set a #{money(target_cents)} goal on #{envelope_label(envelope)}#{" for #{goal_name}" if goal_name}#{" by #{date(due_on)}" if due_on}"
      end

      def detail
        envelope.goal? ? "Replaces the #{money(envelope.goal_cents)} goal#{" (#{envelope.goal_name})" if envelope.goal_name.present?}" : "#{envelope.name} has no goal yet"
      end

      def apply!
        result = Goals::Set.call(envelope, name: goal_name || envelope.goal_name, target_cents: target_cents, due_on: due_on&.iso8601)
        raise Failed, result.errors.full_messages.to_sentence if result.errors.any?
        Gamification::EvaluateJob.perform_later(household.id)
        { "text" => "Set a #{money(target_cents)} goal on #{envelope.name}.", "path" => Rails.application.routes.url_helpers.edit_envelope_path(envelope) }
      end

      private
        def envelope = @envelope ||= find_envelope(envelope_id)
    end
  end
end
