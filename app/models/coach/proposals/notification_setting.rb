module Coach
  module Proposals
    # "Stop telling me about shopping lists", "only tell me about spends over
    # $20", "nothing after nine at night": one change to what Dura may send
    # to the asking person's phone. The same checks as the API and the CLI
    # (Notifications::Settings). Account and security notices cannot be
    # switched off, so they are not a category here.
    class NotificationSetting < Base
      CHANGES = %w[push spends_over all_lists email quiet_hours show_amounts level].freeze

      tool_description "Draft one change to what Dura may send to the person's phone. change is one of: push (a category on or off), " \
        "spends_over (only spends at or above an amount; 0 for every spend), all_lists (shopping list additions even when not shopping), " \
        "email (the one email when something has waited a day), quiet_hours (on, off, or from and to as HH:MM), " \
        "show_amounts (amounts on the lock screen), level (what this household may send: all, needs_me, none). " \
        "Everything still lands in their inbox. Account and security notices cannot be turned off. Nothing changes until they confirm the card."
      tool_param :change, type: :string, description: "push, spends_over, all_lists, email, quiet_hours, show_amounts or level", required: true
      tool_param :category, type: :string, description: "For push: needs_you, money, dates, shopping or coach", required: false
      tool_param :on, type: :boolean, description: "For push, all_lists, email, quiet_hours and show_amounts", required: false
      tool_param :amount, type: :string, description: "For spends_over: an amount like 20 or 12.50; 0 for every spend", required: false
      tool_param :from, type: :string, description: "For quiet_hours: start, HH:MM", required: false
      tool_param :to, type: :string, description: "For quiet_hours: end, HH:MM", required: false
      tool_param :level, type: :string, description: "For level: all, needs_me or none", required: false

      attribute :change, :string
      attribute :category, :string
      attribute :on, :boolean
      attribute :amount_cents, :integer
      attribute :from, :string
      attribute :to, :string
      attribute :level, :string

      validate { errors.add(:base, "Only the person asking can change their notifications.") if user.nil? }
      validate { errors.add(:base, "I can't change that setting.") unless CHANGES.include?(change) }
      validate :complete

      def self.from_tool(args, household:, user:)
        return "Only the person asking can change their notifications." unless user
        cents = Money.parse(args[:amount].to_s) if args[:amount].present?
        new(household: household, user: user, change: args[:change].to_s, category: args[:category].presence&.to_s,
          on: args[:on], amount_cents: (cents if cents.is_a?(Integer)), from: args[:from].presence, to: args[:to].presence,
          level: args[:level].presence&.to_s)
      end

      def summary
        case change
        when "push" then "#{on ? "Send" : "Stop sending"} #{label.downcase} to your phone"
        when "spends_over" then amount_cents.to_i.positive? ? "Only tell your phone about spends of #{household.format_money(amount_cents)} or more" : "Tell your phone about every spend"
        when "all_lists" then on ? "Tell your phone about every shopping list addition" : "Only tell your phone about list additions while you shop"
        when "email" then on ? "Email you when something has waited a day" : "Stop the email when something has waited a day"
        when "quiet_hours" then quiet_summary
        when "show_amounts" then on ? "Show amounts on your lock screen" : "Hide amounts on your lock screen"
        when "level" then "#{household.name} may send your phone #{{ "all" => "everything you have switched on", "needs_me" => "only things that need you", "none" => "nothing" }[level]}"
        end
      end

      def detail = change == "push" && !on ? "They still show in your notifications" : nil

      def apply!
        ::Notifications::Settings.new(user).update(settings_change)
        { "text" => "Saved: #{summary.sub(/\A./, &:downcase)}.",
          "path" => Rails.application.routes.url_helpers.settings_section_path("notifications") }
      rescue ::Notifications::Settings::Invalid => e
        raise Failed, e.message
      end

      private
        def label = ::Notifications::CATEGORIES[category]&.label.to_s

        def quiet_summary
          return "Turn quiet hours off" if on == false
          from && to ? "Keep your phone quiet from #{from} to #{to}" : "Turn quiet hours on"
        end

        def settings_change
          case change
          when "push" then { category: category, push: on }
          when "spends_over" then { category: "money", spends_over: format("%.2f", amount_cents / 100.0) }
          when "all_lists" then { category: "shopping", all_lists: on }
          when "email" then { category: "needs_you", email: on }
          when "quiet_hours" then { quiet_hours: on != false, quiet_from: from, quiet_to: to }.compact
          when "show_amounts" then { show_amounts: on }
          when "level" then { level: level, household_id: household.id }
          end
        end

        def complete
          case change
          when "push"
            errors.add(:base, "Say which kind: #{::Notifications::CATEGORIES.keys.join(", ")}. Account and security notices can't be turned off.") unless ::Notifications::CATEGORIES.key?(category)
            errors.add(:base, "Say on or off.") if on.nil?
          when "spends_over" then errors.add(:base, "Say an amount, or 0 for every spend.") unless amount_cents && amount_cents.between?(0, MAX_CENTS)
          when "all_lists", "email", "show_amounts" then errors.add(:base, "Say on or off.") if on.nil?
          when "quiet_hours"
            errors.add(:base, "Say on, off, or both a start and an end time.") if on.nil? && !(from && to)
            errors.add(:base, "Times look like 21:00.") if [ from, to ].compact.any? { |t| !t.match?(/\A([01]\d|2[0-3]):[0-5]\d\z/) }
          when "level" then errors.add(:base, "Level is all, needs_me or none.") unless NotificationLevel::LEVELS.include?(level)
          end
        end
    end
  end
end
