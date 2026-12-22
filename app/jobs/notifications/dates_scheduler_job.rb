module Notifications
  # Hourly: for each household where it is 08:00 or 18:00, and each savings
  # group where it is 08:00, in its own zone, work out the day's date
  # notifications (Notifications::Dates). Both hours are outside the default
  # quiet hours.
  class DatesSchedulerJob < ApplicationJob
    MORNING = 8
    EVENING = 18

    queue_as :default

    def perform(now = Time.current)
      Household.real.find_each do |household|
        local = now.in_time_zone(household.zone)
        slot = { MORNING => "morning", EVENING => "evening" }[local.hour] or next
        DatesJob.perform_later("household", household.id, local.to_date.iso8601, slot)
      end
      ::Mukando::Group.where(id: ::Mukando::Cycle.open.select(:group_id)).find_each do |group|
        local = now.in_time_zone(group.zone)
        DatesJob.perform_later("group", group.id, local.to_date.iso8601, "morning") if local.hour == MORNING
      end
    end
  end
end
