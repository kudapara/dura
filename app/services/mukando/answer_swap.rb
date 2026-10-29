module Mukando
  # R39 / M6: the other member accepts or declines; the asker can cancel.
  class AnswerSwap < Base
    ANSWERS = %w[accepted declined cancelled].freeze
    attr_reader :group, :user

    def initialize(swap:, user:, answer:)
      @swap, @user, @answer = swap, user, answer.to_s
      @group = swap.cycle.group
    end

    private
      def perform
        raise ArgumentError, "answer must be one of #{ANSWERS}" unless ANSWERS.include?(@answer)
        @swap.lock!
        raise Error, "This swap was already answered." unless @swap.pending?
        raise Error, "This cycle is closed." unless @swap.cycle.open?
        answerer = @answer == "cancelled" ? @swap.asked_by_member : @swap.with_member
        raise Error, "This swap isn't yours to answer." unless answerer.id == actor.id
        if @answer == "accepted"
          a, b = @swap.asked_by_member, @swap.with_member
          SwapRules.movable!(@swap.cycle, a, b)
          turns = @swap.cycle.turns.where(member: [ a, b ]).lock.to_a
          first, second = turns
          first_index = first.month_index
          first.update!(month_index: second.month_index)
          second.update!(month_index: first_index) # unique constraint is deferred to commit
        end
        @swap.update!(status: @answer, decided_at: Time.current)
        @swap
      end
  end
end
