module Notifications
  # Writes inbox rows. One event lands once per person (the unique key), and
  # an event of a bundling kind joins the open row for it. Serialised per
  # person with an advisory lock, so two spends committing together cannot
  # both decide to start a new row.
  module Inbox
    module_function

    # Returns the row, or nil when this person has already been told.
    def add(user:, kind:, subject:, household:, actor: nil, params: {}, now: Time.current)
      Notification.transaction do
        lock(user)
        key = kind.dedup_key(subject, params)
        next nil if Notification.exists?(user_id: user.id, key: key)

        bundle = kind.bundle_key(subject: subject, household: household, actor: actor)
        open = open_bundle(user, bundle, kind, now)
        if open
          kind.join(open, subject, params)
          open.update!(bumped_at: now, read_at: nil)
          open
        else
          Notification.create!(user: user, household: household, actor: actor, kind: kind.key, subject: subject,
            key: key, bundle: bundle, params: kind.params_for(subject).merge(params), bumped_at: now)
        end
      end
    end

    # The same event again later (the next nudge for a bill): the row comes
    # back to the top, unread, instead of a second one appearing.
    def bump(user:, kind:, subject:, household:, now: Time.current)
      Notification.transaction do
        lock(user)
        row = Notification.find_or_initialize_by(user_id: user.id, key: kind.dedup_key(subject))
        row.assign_attributes(household: household, kind: kind.key, subject: subject, bumped_at: now, read_at: nil)
        row.save!
        row
      end
    end

    def open_bundle(user, bundle, kind, now)
      return if bundle.nil? || kind.bundle_window.nil?
      Notification.where(user_id: user.id, bundle: bundle, created_at: (now - kind.bundle_window)..)
        .order(created_at: :desc).first
    end

    def lock(user)
      Notification.connection.execute(
        Notification.sanitize_sql_array([ "SELECT pg_advisory_xact_lock(hashtext('dura_notifications'), ?)", Integer(user.id) ]))
    end
  end
end
