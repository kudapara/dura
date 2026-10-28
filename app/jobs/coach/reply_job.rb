module Coach
  # Streams one coach answer into the page (PRD §8.2) on the per-user,
  # per-household stream [household, user, :coach].
  class ReplyJob < ApplicationJob
    queue_as :default
    discard_on ActiveRecord::RecordNotFound

    def perform(assistant_message_id)
      reply = CoachMessage.find(assistant_message_id)
      household, user = reply.household, reply.user
      stream = [ household, user, :coach ]

      unless Coach.configured?
        return finish(reply, stream, Coach::UNCONFIGURED_MESSAGE, status: "unconfigured")
      end
      # Checked again here, not only when the question was asked: a withdrawal
      # in between stops the call (K-5: the asker's own AI consent).
      unless AiGate.allowed?(household: household, user: user)
        return finish(reply, stream, AiGate::OFF_MESSAGE, status: "ai_off")
      end

      history = CoachMessage.history_for(household, user).reject { |m| m.id == reply.id }
      question = history.pop
      chat = Coach.chat(household, user: user)
      history.each { |m| chat.add_message(role: m.role.to_sym, content: m.content) }

      text = +""
      response = chat.ask(question&.content.to_s) do |chunk|
        next if chunk.content.blank?
        text << chunk.content
        Turbo::StreamsChannel.broadcast_update_to(*stream, target: "coach_message_#{reply.id}_content", html: ERB::Util.html_escape(text))
      end

      tokens = Coach.tokens_used(response)
      Coach.log_usage(household, tokens: tokens, kind: "chat")
      finish(reply, stream, response.content.to_s.presence || text.presence || Coach::ERROR_MESSAGE, tokens: tokens)
    rescue RubyLLM::Error, Faraday::Error, Timeout::Error => e
      Rails.logger.warn({ event: "coach.error", household_id: reply&.household_id, error: e.class.name, message: e.message.truncate(200) }.to_json)
      finish(reply, stream, Coach::ERROR_MESSAGE, status: "error") if reply
    end

    private
      def finish(reply, stream, content, status: "done", tokens: 0)
        reply.update!(content: content, status: status, tokens: tokens)
        Turbo::StreamsChannel.broadcast_replace_to(*stream, target: "coach_message_#{reply.id}",
          partial: "coaches/message", locals: { message: reply })
      end
  end
end
