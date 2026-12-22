module Notifications
  # Tells the pages a person has open (the signed stream [user, :notifications],
  # subscribed in the layout) that a row arrived or changed. A visible page
  # shows the toast, updates the bell and answers "seen", which is what stops
  # the push. Only the row's own in-app words travel here, to its own reader.
  module Live
    module_function

    def announce(notification)
      user = notification.user
      Turbo::StreamsChannel.broadcast_action_to(user, :notifications, action: "notification", attributes: {
        "data-id": notification.id,
        "data-message": notification.kind_class.toast ? notification.text : nil,
        "data-path": routes.open_notification_path(notification),
        # Only a line the page really showed counts as seen (and stops the push).
        "data-seen-url": (routes.seen_notification_path(notification) if notification.kind_class.toast),
        "data-count": (badge = Notifications.badge(user)).needs_you,
        "data-unread": badge.unread
      }.compact)
    end

    def routes = Rails.application.routes.url_helpers
  end
end
