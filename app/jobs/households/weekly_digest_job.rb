module Households
  # Monday morning for one household (enqueued by Coach::WeeklyInsightScheduler
  # at 07:xx household-local time): write this week's coach insight, then email
  # the digest to each subscribed member.
  #
  # The insight is generated for every real household, pockets included, even
  # when nobody gets an email. The email only goes out for real shared
  # households with at least one entry; private pockets and sample households
  # never send.
  class WeeklyDigestJob < ApplicationJob
    queue_as :default
    discard_on ActiveRecord::RecordNotFound

    def perform(household_id)
      household = Household.find(household_id)
      return if household.demo?

      Coach::WeeklyInsightJob.perform_now(household.id)
      return unless self.class.sends_for?(household)

      period_start = household.today.beginning_of_week(:monday)
      self.class.recipients(household).each { |user| deliver(household, user, period_start) }
    end

    def self.sends_for?(household)
      !household.demo? && !household.pocket? && household.entries.exists?
    end

    def self.recipients(household)
      household.users.merge(User.enabled).merge(User.digest_subscribed).order(:id).select(&:reachable_by_email?)
    end

    private
      # Claim the (household, user, week) row first: a retry or a second job for
      # the same week hits the unique index and skips. If enqueueing the email
      # fails, release the claim so the retry can send it.
      def deliver(household, user, period_start)
        digest = WeeklyDigest.create!(household: household, user: user, period_start: period_start, sent_at: Time.current)
        begin
          DigestsMailer.weekly(user, household, period_start).deliver_later
        rescue StandardError
          digest.destroy
          raise
        end
      rescue ActiveRecord::RecordNotUnique
        nil
      end
  end
end
