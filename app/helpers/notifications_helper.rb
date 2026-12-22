module NotificationsHelper
  # The bell in the shell: a link to the inbox with the unread count. The
  # count is also kept live by the "notification" stream action.
  def notification_bell(css:, id:, label: nil)
    count = notification_unread_count
    link_to notifications_path, class: "#{css} bell", id: id,
      aria: { label: count.zero? ? "Notifications" : "Notifications, #{count} new", current: (controller_name == "notifications" ? "page" : nil) } do
      safe_join([ icon("bell"), (tag.span(label) if label),
        tag.span(count.zero? ? "" : count, class: "bell-count", data: { bell_count: true }, hidden: count.zero?, aria: { hidden: true }) ].compact)
    end
  end

  def notification_unread_count
    @notification_unread_count ||= Notifications.unread_count(Current.user)
  end

  def notification_day(day)
    today = Current.household.today
    return "Today" if day == today
    return "Yesterday" if day == today - 1
    l(day, format: day.year == today.year ? "%-d %B" : "%-d %B %Y")
  end

  def notification_when(notification)
    at = notification.bumped_at.in_time_zone(Current.household.zone)
    at.to_date == Current.household.today ? at.strftime("%H:%M") : at.strftime("%-d %b, %H:%M")
  end
end
