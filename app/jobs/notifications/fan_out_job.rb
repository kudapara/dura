module Notifications
  # One event, told to each person it concerns: an inbox row (always), a
  # signal to any page they have open, and a delivery job that pushes later
  # unless they saw it there first.
  class FanOutJob < ApplicationJob
    queue_as :default
    discard_on ActiveJob::DeserializationError

    def perform(kind_key, subject, household_id, actor_id = nil)
      kind = Notifications.kind(kind_key) or return
      household = Household.find_by(id: household_id) or return
      return if household.demo?
      actor = User.find_by(id: actor_id) if actor_id

      kind.recipients(subject: subject, household: household, actor: actor).each do |user|
        next if actor && user.id == actor.id
        next if user.disabled?

        row = Inbox.add(user: user, kind: kind, subject: subject, household: household, actor: actor)
        next unless row&.visible?

        Live.announce(row)
        DeliverJob.set(wait: kind.wait).perform_later(row.id, row.count)
      end
    end
  end
end
