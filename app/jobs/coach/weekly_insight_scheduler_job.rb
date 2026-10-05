module Coach
  # Runs hourly; enqueues WeeklyInsightJob for households where it is Monday
  # 07:00–07:59 local time (each household has its own time zone).
  class WeeklyInsightSchedulerJob < ApplicationJob
    queue_as :default

    def perform(now: Time.current)
      Household.real.find_each do |household|
        local = now.in_time_zone(household.zone)
        next unless local.monday? && local.hour == 7
        WeeklyInsightJob.perform_later(household.id)
      end
    end
  end
end
