module Coach
  # One short insight per household per week (PRD §8.4).
  class WeeklyInsightJob < ApplicationJob
    queue_as :default
    discard_on ActiveRecord::RecordNotFound

    PROMPT = "Write this week's check-in for the household: one or two sentences on how the month is going and, " \
             "if something needs attention, one concrete next step. Plain text, under 60 words.".freeze

    def perform(household_id)
      household = Household.find(household_id)
      week_start = household.today.beginning_of_week(:monday)
      return if household.insights.exists?(period_start: week_start)
      return unless Coach.configured?
      return unless household.entries.exists?

      response = Coach.chat(household).ask(PROMPT)
      Coach.log_usage(household, tokens: response.input_tokens.to_i + response.output_tokens.to_i, kind: "weekly_insight")
      content = response.content.to_s.strip
      return if content.blank?
      household.insights.create!(period_start: week_start, content: content, generated_at: Time.current)
    rescue ActiveRecord::RecordNotUnique
      nil
    rescue RubyLLM::Error, Faraday::Error => e
      Rails.logger.warn({ event: "coach.insight_error", household_id: household_id, error: e.class.name }.to_json)
    end
  end
end
