module Goals
  # The one write path for an envelope's savings goal (web, API and CLI all
  # land here). A goal is one per envelope in v1, on the envelope itself:
  # target (goal_cents), name (goal_name) and an optional target date
  # (goal_due_on). Changing the target resets the 25/50/75/100 milestones
  # (PRD F10), and any change restarts the straight line that "ahead or
  # behind" is measured against (goal_set_on).
  class Set
    def self.call(...) = new(...).call

    def initialize(envelope, name: nil, target_cents: 0, due_on: nil)
      @envelope = envelope
      @name = name
      @target_cents = target_cents.to_i
      @due_on = due_on
    end

    attr_reader :envelope

    def call
      target = @target_cents
      due = cast_date(@due_on)
      before = envelope.goal_cents

      envelope.assign_attributes(
        goal_cents: target,
        goal_name: target.positive? ? @name.to_s.strip.presence : nil,
        goal_due_on: due,
        goal_set_on: goal_set_on(target, due)
      )
      return envelope unless envelope.valid?

      Envelope.transaction do
        # Milestones are keyed by goal, so a new target starts them over.
        envelope.household.piggy_milestones.where(envelope_id: envelope.id).delete_all if target != before
        envelope.save!
      end
      envelope
    end

    private
      def goal_set_on(target, due)
        return nil unless target.positive?
        # Same plan: keep the line. New target or date: restart it today.
        return envelope.goal_set_on if envelope.goal_set_on && target == envelope.goal_cents && due == envelope.goal_due_on
        envelope.household.today
      end

      # A date input sends YYYY-MM-DD; blank clears. Anything else is left to
      # the model's date cast (it becomes nil), never a 500.
      def cast_date(value)
        return nil if value.blank?
        Date.iso8601(value.to_s)
      rescue Date::Error
        nil
      end
  end
end
