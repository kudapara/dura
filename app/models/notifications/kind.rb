module Notifications
  # One kind of notification: who is told, how it bundles, and every word of
  # it. Subclasses live in notifications/kinds and are listed in
  # Notifications.kinds. An instance wraps one inbox row and writes its text
  # from the live records.
  class Kind
    include ActionView::Helpers::TextHelper

    class_attribute :key, :category
    # Seconds between the event and its push. The app uses them to say "the
    # person already saw this" (Notification#seen?), and bundles to fill.
    class_attribute :wait, default: 2.minutes
    # How long later events of this kind join the same row. nil: never.
    class_attribute :bundle_window, default: nil
    # Counts toward the daily cap of activity pushes.
    class_attribute :capped, default: false
    # Sits under "Needs you" until resolved? says it is done.
    class_attribute :actionable, default: false
    # How long a push service may hold it for a phone that is off, and how
    # hard it should try to wake one.
    class_attribute :ttl, default: 12.hours
    class_attribute :urgency, default: "normal"
    # Whether the app shows a toast when it arrives while the person is there.
    class_attribute :toast, default: true

    class << self
      # The people to tell. The actor is dropped by the fan-out.
      def recipients(subject:, household:, actor:)
        household.users.merge(User.enabled).to_a
      end

      # Lands once per person per key.
      def dedup_key(subject) = "#{key}:#{subject.class.name.underscore}:#{subject.id}"

      # What later events join, or nil to stand alone.
      def bundle_key(subject:, household:, actor:) = nil

      def params_for(subject) = {}

      # A later event joins an open row.
      def join(notification, subject)
        notification.count += 1
      end
    end

    attr_reader :notification

    def initialize(notification)
      @notification = notification
    end

    delegate :subject, :actor, :household, :user, :params, :count, to: :notification

    # The records it speaks of are still there.
    def visible? = subject.present?
    # Still worth a push when the delivery job runs.
    def still_true? = visible?
    # For actionable kinds: someone has dealt with it.
    def resolved? = true
    # This person's own options for the kind (a spend amount, say).
    def push_for?(_preference) = true

    def icon = "bell"
    def detail = nil
    def path = routes.root_path
    def push_body(amounts:) = (detail if amounts)

    private
      def routes = Rails.application.routes.url_helpers
      def who = actor&.display_name || "Someone"
      def money(cents, code = nil) = household.format_money(cents, code)
  end
end
