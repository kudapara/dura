module Notifications
  # A person's notification settings, read and changed the same way from the
  # API, the CLI and the coach (the Settings page has its own small forms).
  # Every change is checked here, so no surface can store a value the others
  # would not accept.
  class Settings
    class Invalid < StandardError; end

    KEYS = %w[category push email spends_over all_lists quiet_hours quiet_from quiet_to show_amounts level household_id group_id].freeze

    def initialize(user) = @user = user

    def to_h
      {
        categories: CATEGORIES.values.map { |category| category_row(category) },
        quiet_hours: { enabled: @user.quiet_hours_enabled, from: @user.quiet_hours_start, to: @user.quiet_hours_end },
        show_amounts: @user.bill_reminder_show_amounts,
        push_devices: @user.web_push_subscriptions.count,
        households: @user.memberships.includes(:household).order(:household_id).reject { |m| m.household.pocket? }.map { |m|
          { household_id: m.household_id, name: m.household.name, level: m.notifications_level, muted_until: m.notifications_muted_until&.iso8601 }
        },
        groups: group_members.map { |m| { group_id: m.group_id, name: m.group.name, level: m.notifications_level } },
        always_sent: SECURITY.label
      }
    end

    # changes: a Hash with any of KEYS. Raises Invalid with words for people.
    def update(changes)
      changes = changes.to_h.stringify_keys.slice(*KEYS)
      raise Invalid, "Nothing to change." if changes.empty?

      User.transaction do
        category(changes) if changes.key?("category")
        person(changes)
        level(changes) if changes.key?("level")
      end
      @user.notification_preferences.reset
      to_h
    rescue ActiveRecord::RecordInvalid => e
      raise Invalid, e.record.errors.full_messages.to_sentence
    end

    private
      def category_row(category)
        preference = NotificationPreference.for(@user, category.key)
        row = { key: category.key, label: category.label, push: preference.push }
        row[:email] = preference.email if category.key == "needs_you"
        row[:spends_over_cents] = preference.options["spends_over_cents"].to_i if category.key == "money"
        row[:all_lists] = preference.options["all_lists"] == true if category.key == "shopping"
        row
      end

      def category(changes)
        key = changes["category"].to_s
        raise Invalid, "category must be one of #{CATEGORIES.keys.join(", ")}." unless CATEGORIES.key?(key)
        preference = @user.notification_preferences.find_or_initialize_by(category: key)
        preference.push = bool(changes["push"]) if changes.key?("push")
        preference.email = bool(changes["email"]) if changes.key?("email") && key == "needs_you"
        if changes.key?("spends_over") && key == "money"
          cents = Money.parse(changes["spends_over"].to_s)
          raise Invalid, "spends_over must be an amount like 20 or 12.50, or 0 for every spend." unless cents.is_a?(Integer) && cents >= 0
          preference.options = preference.options.merge("spends_over_cents" => cents)
        end
        preference.options = preference.options.merge("all_lists" => bool(changes["all_lists"])) if changes.key?("all_lists") && key == "shopping"
        preference.save!
      end

      def person(changes)
        attrs = {}
        attrs[:quiet_hours_enabled] = bool(changes["quiet_hours"]) if changes.key?("quiet_hours")
        attrs[:quiet_hours_start] = changes["quiet_from"].to_s if changes.key?("quiet_from")
        attrs[:quiet_hours_end] = changes["quiet_to"].to_s if changes.key?("quiet_to")
        attrs[:bill_reminder_show_amounts] = bool(changes["show_amounts"]) if changes.key?("show_amounts")
        @user.update!(attrs) if attrs.any?
      end

      # One household's or one savings group's level: say which.
      def level(changes)
        value = changes["level"].to_s
        raise Invalid, "level must be all, needs_me or none." unless NotificationLevel::LEVELS.include?(value)
        record = if changes["group_id"].present?
          group_members.find { |m| m.group_id == changes["group_id"].to_i }
        elsif changes["household_id"].present?
          @user.memberships.find_by(household_id: changes["household_id"])
        end
        raise Invalid, "Say which household (household_id) or savings group (group_id) the level is for." unless record
        record.update!(notifications_level: value)
      end

      def group_members = @group_members ||= ::Mukando::Member.active.where(user_id: @user.id).includes(:group).order(:id).to_a
      def bool(value) = ActiveModel::Type::Boolean.new.cast(value)
  end
end
