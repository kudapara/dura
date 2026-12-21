# Settings > Notifications: what Dura may push to this person. Each control
# is its own small form (SettingsResponder); the inbox itself is never
# switched off, only what reaches the phone.
class NotificationSettingsController < ApplicationController
  include SettingsResponder

  MUTES = { "hour" => "for an hour", "morning" => "until tomorrow morning", "off" => nil }.freeze

  def update
    if params.key?(:category) then update_category
    elsif params.key?(:quiet_hours) || params.key?(:quiet_from) then update_quiet_hours
    elsif params.key?(:level) then update_level
    elsif params.key?(:mute) then update_mute
    else head :unprocessable_entity
    end
  end

  private
    def update_category
      category = Notifications::CATEGORIES[params[:category].to_s] or return head(:unprocessable_entity)
      preference = Current.user.notification_preferences.find_or_initialize_by(category: category.key)
      preference.push = cast(params[:push]) if params.key?(:push)
      if params.key?(:spends)
        cents = params[:spends] == "over" ? Money.parse(params[:spends_over].to_s).to_i : 0
        preference.options = preference.options.merge("spends_over_cents" => [ cents, 0 ].max)
      end
      preference.save!
      respond_setting "notifications", "notify-#{category.key}#{"-spends" if params.key?(:spends)}", category_notice(category, preference)
    end

    def category_notice(category, preference)
      return "#{category.label}: off for your phone. Still in your inbox." unless preference.push
      over = preference.options["spends_over_cents"].to_i
      return "Saved. Spends of #{Current.household.format_money(over)} or more, and any from an envelope you keep." if category.key == "money" && over.positive?
      "#{category.label}: on."
    end

    def update_quiet_hours
      user = Current.user
      attrs = {}
      attrs[:quiet_hours_enabled] = cast(params[:quiet_hours]) if params.key?(:quiet_hours)
      attrs[:quiet_hours_start] = params[:quiet_from] if params[:quiet_from].present?
      attrs[:quiet_hours_end] = params[:quiet_to] if params[:quiet_to].present?
      id = params.key?(:quiet_hours) ? "quiet-hours" : "quiet-hours-when"
      if user.update(attrs)
        respond_setting "notifications", id, user.quiet_hours_enabled ? "Quiet from #{user.quiet_hours_start} to #{user.quiet_hours_end}." : "Quiet hours are off."
      else
        message = user.errors.full_messages.to_sentence
        user.restore_attributes
        respond_setting "notifications", id, message, ok: false
      end
    end

    def update_level
      if current_membership.update(notifications_level: params[:level])
        respond_setting "notifications", "household-level", "Saved for #{Current.household.name}."
      else
        respond_setting "notifications", "household-level", "Pick one of the three.", ok: false
      end
    end

    def update_mute
      return head(:unprocessable_entity) unless MUTES.key?(params[:mute])
      zone = Current.household.zone
      now = Time.current.in_time_zone(zone)
      until_time = case params[:mute]
      when "hour" then now + 1.hour
      when "morning" then (now.to_date + 1).in_time_zone(zone).change(hour: 7)
      end
      current_membership.update!(notifications_muted_until: until_time)
      redirect_to settings_section_path("notifications", anchor: "household-notifications"), status: :see_other,
        notice: until_time ? "#{Current.household.name} is quiet #{MUTES[params[:mute]]}." : "#{Current.household.name} can notify you again."
    end

    def cast(value) = ActiveModel::Type::Boolean.new.cast(value)
end
