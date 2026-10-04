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

      # Milestones are keyed by goal, so changing the goal resets them.
      def award_milestones
        piggy = @household.piggy
        return [] unless piggy&.goal_cents&.positive?
        pct = piggy.balance_cents * 100 / piggy.goal_cents
        reached = PiggyMilestone::THRESHOLDS.select { |t| pct >= t }
        have = @household.piggy_milestones.where(envelope: piggy, goal_cents: piggy.goal_cents).pluck(:threshold)
        new_ones = (reached - have).filter_map do |t|
          @household.piggy_milestones.create!(envelope: piggy, goal_cents: piggy.goal_cents, threshold: t, reached_at: Time.current)
        rescue ActiveRecord::RecordNotUnique
          nil
        end
        # Celebrate only the highest newly crossed threshold, like the prototype.
        new_ones.max_by(&:threshold) ? [ new_ones.max_by(&:threshold) ] : []
      end
  end
end
