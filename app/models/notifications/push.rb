module Notifications
  # The rules between an inbox row and a phone. A push goes out only if the
  # row is still true, the person has not already seen it, their settings
  # allow it, it is not quiet hours and the day's cap has room. Every answer
  # is a symbol, so tests and logs can say why a push was or was not sent.
  #
  # The payload is the Declarative Web Push format (an RFC 8030 body that
  # Safari 18.4+ shows without running any script; every other browser runs
  # the service worker, which reads the same fields). Its words are the
  # kind's fixed templates: nothing a person typed, and no amount unless the
  # person turned amounts on.
  module Push
    module_function

    def deliver(notification, now: Time.current, quiet: true)
      user = notification.user
      return :gone unless notification.visible? && notification.still_true?
      return :seen if notification.seen? || notification.read_at.present?
      return :off unless allowed?(notification, now: now)
      return :no_device unless user.web_push_subscriptions.exists?

      if quiet && (until_time = user.quiet_until(now, zone: zone_for(notification)))
        notification.update!(held_until: until_time)
        MorningJob.set(wait_until: until_time).perform_later(user.id)
        return :held
      end
      return :capped if capped?(notification, now: now)

      send_to_devices(user, payload(notification), notification.kind_class, topic: "n#{notification.id}") or return :failed
      notification.update!(pushed_at: now, held_until: nil)
      log(notification, "sent")
      :sent
    end

    # What was held overnight, in one go: a single line stays itself, several
    # become one "3 new things" that opens the inbox.
    def deliver_held(user, now: Time.current)
      Notification.transaction do
        Inbox.lock(user)
        rows = user.notifications.where(pushed_at: nil, held_until: ..now).newest_first
          .includes(:subject, :actor, :household).select do |row|
            row.visible? && row.still_true? && !row.seen? && row.read_at.nil? && allowed?(row, now: now)
          end
        user.notifications.where(pushed_at: nil, held_until: ..now).update_all(held_until: nil)
        next :nothing if rows.empty? || !user.web_push_subscriptions.exists?
        next deliver(rows.first, now: now, quiet: false) if rows.one?

        send_to_devices(user, summary_payload(user, rows.size), Kind, topic: "held#{user.id}") or next :failed
        Notification.where(id: rows.map(&:id)).update_all(pushed_at: now)
        :sent
      end
    end

    # The person's settings: still a member, the household's level and mute,
    # the category switch and the kind's own option.
    def allowed?(notification, now: Time.current)
      user = notification.user
      kind = notification.kind_class
      return false if user.disabled?

      if notification.household
        membership = notification.household.memberships.find_by(user_id: user.id) or return false
        return false if membership.notifications_muted?(now)
        return false if membership.notifications_level == "none"
        return false if membership.notifications_level == "needs_me" && kind.category != "needs_you"
      end
      preference = NotificationPreference.for(user, kind.category)
      preference.push && notification.presenter.push_for?(preference)
    end

    def capped?(notification, now: Time.current)
      return false unless notification.kind_class.capped && notification.pushed_at.nil?
      capped_kinds = Notifications.kinds.values.select(&:capped).map(&:key)
      notification.user.notifications.where(kind: capped_kinds, pushed_at: (now - 24.hours)..).count >= DAILY_CAP
    end

    def payload(notification)
      presenter = notification.presenter
      amounts = notification.user.bill_reminder_show_amounts
      message(title: presenter.push_title, body: presenter.push_body(amounts: amounts),
        url: routes.open_notification_url(notification, from: "push", **host), tag: "n-#{notification.id}",
        badge: Notifications.unread_count(notification.user))
    end

    def summary_payload(user, count)
      message(title: "#{count} new things in Dura", body: "Open Dura to see what happened while it was quiet.",
        url: routes.notifications_url(**host), tag: "held", badge: Notifications.unread_count(user))
    end

    def message(title:, body:, url:, tag:, badge:)
      { web_push: 8030, notification: { title: title.to_s.truncate(80), body: body.to_s.truncate(140).presence,
        navigate: url, tag: tag, lang: "en", app_badge: badge.to_s }.compact }.to_json
    end

    def send_to_devices(user, payload, kind, topic:)
      sent = user.web_push_subscriptions.recent_first.to_a.count do |subscription|
        subscription.push(payload, ttl: kind.ttl.to_i, urgency: kind.urgency, topic: topic)
      end
      sent.positive?
    end

    def zone_for(notification)
      (notification.household || notification.user.households.first)&.zone || Time.zone
    end

    def host = Rails.application.config.action_mailer.default_url_options || {}
    def routes = Rails.application.routes.url_helpers

    # Ids and the kind only: never a word of the notification.
    def log(notification, event)
      Rails.logger.info({ event: "notification.#{event}", kind: notification.kind, notification_id: notification.id,
        user_id: notification.user_id }.to_json)
    end
  end
end
