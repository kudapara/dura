module Notifications
  # Pushes one inbox row to the person's devices, if it is still worth it.
  # Runs a little after the event (Kind.wait), so by now the app may have
  # shown it, more events may have joined it, or it may no longer be true.
  #
  # `count` is the row's count when this job was queued: a later event queues
  # its own job, so only the newest one sends (the bundle goes out once, when
  # things have been quiet for the wait).
  class DeliverJob < ApplicationJob
    queue_as :default

    def perform(notification_id, count = nil, now: Time.current)
      notification = Notification.find_by(id: notification_id) or return
      return if count && notification.count != count

      Push.deliver(notification, now: now)
    end
  end
end
