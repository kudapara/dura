module Coach
  # The mid-week heads-up (docs/brainstorms/2026-12-21-notifications-design.md,
  # "Where a model decides"). On Wednesday evening the coach looks at the
  # same household data as the weekly check-in and decides whether anything
  # is worth interrupting the household for before the week ends. If it says
  # nothing is, nothing is stored and nobody is told. At most one a week.
  #
  # The note is shown on the table like the check-in. The push says only
  # that a note is there (Notifications::Kinds::CoachHeadsUp).
  class HeadsUpJob < ApplicationJob
    WDAY = 3
    NOTHING = "NOTHING".freeze

    PROMPT = "It is the middle of the week. Look at this household's month so far: spending pace against the days left, " \
             "envelopes close to empty or borrowing, bills due before more income arrives, income that was expected and has " \
             "not arrived. Decide whether ONE thing is worth interrupting them for today, meaning that acting before the " \
             "weekend would change how their month ends. Most weeks nothing is. If nothing is, reply with exactly #{NOTHING} " \
             "and no other word. If something is, write one or two plain sentences, under 50 words, that name it and one " \
             "concrete next step.".freeze

    queue_as :default
    discard_on ActiveRecord::RecordNotFound

    def perform(household_id)
      household = Household.find(household_id)
      today = household.today
      week = today.beginning_of_week(:monday)..today.end_of_week(:monday)
      return if household.demo? || household.pocket?
      return if household.insights.heads_up.exists?(period_start: week)
      return unless Coach.configured? && household.entries.exists?
      return unless AiGate.allowed?(household: household, user: nil)

      response = Coach.chat(household, user: nil).ask(PROMPT)
      Coach.log_usage(household, tokens: Coach.tokens_used(response), kind: "heads_up")
      content = response.content.to_s.strip
      return if content.blank? || content.upcase.start_with?(NOTHING)

      insight = household.insights.create!(kind: "heads_up", period_start: today, content: content, generated_at: Time.current)
      Notifications.publish(:coach_heads_up, subject: insight, household: household)
    rescue ActiveRecord::RecordNotUnique
      nil
    rescue RubyLLM::Error, Faraday::Error => e
      Rails.logger.warn({ event: "coach.heads_up_error", household_id: household_id, error: e.class.name }.to_json)
    end
  end
end
