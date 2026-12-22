module Notifications
  # A day after something started waiting on a person: if it still waits,
  # they have not seen it, and Dura has no phone of theirs to tell, send one
  # email. Savings group kinds never get here (M14: no email but the invite).
  class FallbackJob < ApplicationJob
    AFTER = 24.hours

    queue_as :default

    def perform(notification_id)
      notification = Notification.find_by(id: notification_id) or return
      return unless self.class.send?(notification)

      NotificationsMailer.waiting(notification).deliver_later
    end

    def self.send?(notification)
      user = notification.user
      notification.kind_class&.email == :fallback && notification.needs_you? &&
        notification.read_at.nil? && notification.seen_at.nil? && notification.pushed_at.nil? &&
        !user.web_push_subscriptions.exists? && notification.presenter.entitled? &&
        NotificationPreference.for(user, notification.category).email && user.reachable_by_email?
    end
  end
end
