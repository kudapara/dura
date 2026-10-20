module Coach
  # Runs hourly; for households where it is Monday 07:00–07:59 local time (each
  # household has its own time zone) enqueues Households::WeeklyDigestJob, which
  # writes the week's insight and then emails the digest.
  class WeeklyInsightSchedulerJob < ApplicationJob
    queue_as :default

    def perform(now: Time.current)
      Household.real.find_each do |household|
        local = now.in_time_zone(household.zone)
        next unless local.monday? && local.hour == 7
        Households::WeeklyDigestJob.perform_later(household.id)
      end
    end
  end
end
