module Coaches
  class MessagesController < ApplicationController
    rate_limit to: Rails.configuration.x.coach.daily_message_limit, within: 1.day,
      by: -> { "#{Current.user.id}:#{Current.household.id}" }, name: "coach-daily",
      with: -> { render_limited }

    def create
      content = params.dig(:message, :content).to_s.strip.first(500)
      return head(:unprocessable_entity) if content.blank?

      @question = CoachMessage.create!(household: Current.household, user: Current.user, role: "user", content: content)
      if !AiGate.allowed?(household: Current.household, user: Current.user)
        @reply = CoachMessage.create!(household: Current.household, user: Current.user, role: "assistant",
          status: "ai_off", content: AiGate::OFF_MESSAGE)
      elsif Coach.configured?
        @reply = CoachMessage.create!(household: Current.household, user: Current.user, role: "assistant", status: "pending")
        Coach::ReplyJob.perform_later(@reply.id)
        # An inline queue (tests, a dev box) has already answered: show that.
        @reply.reload
      else
        @reply = CoachMessage.create!(household: Current.household, user: Current.user, role: "assistant",
          status: "unconfigured", content: Coach::UNCONFIGURED_MESSAGE)
      end
      trim_history
      render :create, formats: :turbo_stream
    end

    private
      def render_limited
        @limited = CoachMessage.new(role: "assistant", status: "error",
          content: "That's #{Rails.configuration.x.coach.daily_message_limit} questions today. The coach will be back tomorrow.")
        render :limited, formats: :turbo_stream, status: :too_many_requests
      end

      # Keep the last N messages per user per household (PRD §8.2).
      def trim_history
        keep = CoachMessage.where(household: Current.household, user: Current.user)
          .order(created_at: :desc, id: :desc).limit(Rails.configuration.x.coach.history_size * 2).select(:id)
        CoachMessage.where(household: Current.household, user: Current.user).where.not(id: keep).delete_all
      end
  end
end
