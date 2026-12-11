module Gamification
  # Awards new stamps and piggy milestones. Returns what was newly earned so the
  # job can broadcast celebrations. Idempotent (unique indexes back it up).
  class Evaluator
    Result = Data.define(:stamps, :milestones)

    def initialize(household)
      @household = household
    end

    def call
      Result.new(stamps: award_stamps, milestones: award_milestones)
    end

    private
      def award_stamps
        have = @household.stamps.pluck(:key)
        Stamps::ALL.reject { |s| have.include?(s.key) }.select { |s| s.earned?(@household) }.filter_map do |s|
          @household.stamps.create!(key: s.key, awarded_at: Time.current) && s
        rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
          nil
        end
      end

      # Milestones are keyed by envelope and goal, so changing a goal resets
      # them. Any envelope with a savings goal earns them, not just the piggy.
      def award_milestones
        @household.envelopes.active.select(&:goal?).filter_map { |envelope| highest_new_milestone(envelope) }
      end

      def highest_new_milestone(envelope)
        pct = envelope.balance_cents * 100 / envelope.goal_cents
        reached = PiggyMilestone::THRESHOLDS.select { |t| pct >= t }
        have = @household.piggy_milestones.where(envelope_id: envelope.id, goal_cents: envelope.goal_cents).pluck(:threshold)
        new_ones = (reached - have).filter_map do |t|
          @household.piggy_milestones.create!(envelope: envelope, goal_cents: envelope.goal_cents, threshold: t, reached_at: Time.current)
        rescue ActiveRecord::RecordNotUnique
          nil
        end
        # Celebrate only the highest newly crossed threshold, like the prototype.
        new_ones.max_by(&:threshold)
      end
  end
end
