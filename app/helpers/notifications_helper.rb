module NotificationsHelper
  # The bell in the shell: a link to the inbox. Its number is how many things
  # are waiting on the person; with none waiting, a plain dot says something
  # else is new. Both are kept live by the "notification" stream action.
  def notification_bell(css:, id:, label: nil)
    badge = notification_badge
    count = badge.needs_you
    name = if count.positive? then "Notifications, #{count} waiting for you"
    elsif badge.unread then "Notifications, something new"
    else "Notifications"
    end
    link_to notifications_path, class: "#{css} bell", id: id,
      aria: { label: name, current: (controller_name == "notifications" ? "page" : nil) } do
      safe_join([ icon("bell"), (tag.span(label) if label),
        tag.span(count.zero? ? "" : count, class: "bell-count", data: { bell_count: true, dot: (true if count.zero? && badge.unread) },
          hidden: !badge.any?, aria: { hidden: true }) ].compact)
    end
  end

  def notification_badge
    @notification_badge ||= Notifications.badge(Current.user)
  end

  # Times in the inbox are told in the open household's zone, or the
  # server's for a person who has no household (a savings group member).
  def notification_zone = Current.household&.zone || Time.zone

  def notification_day(day)
    today = Time.current.in_time_zone(notification_zone).to_date
    return "Today" if day == today
    return "Yesterday" if day == today - 1
    l(day, format: day.year == today.year ? "%-d %B" : "%-d %B %Y")
  end

  def notification_when(notification)
    at = notification.bumped_at.in_time_zone(notification_zone)
    at.to_date == Time.current.in_time_zone(notification_zone).to_date ? at.strftime("%H:%M") : at.strftime("%-d %b, %H:%M")
  end
end
