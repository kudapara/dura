module Notifications
  # One household's or one savings group's date notifications for one slot
  # of one day.
  class DatesJob < ApplicationJob
    queue_as :default

    def perform(owner, id, date, slot)
      today = Date.iso8601(date)
      if owner == "group"
        group = ::Mukando::Group.find_by(id: id) or return
        Dates.group_morning(group, today)
      else
        household = Household.find_by(id: id) or return
        return if household.demo?
        slot == "evening" ? Dates.household_evening(household, today) : Dates.household_morning(household, today)
      end
    end
  end
end
