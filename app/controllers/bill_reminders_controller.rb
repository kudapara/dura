# Settings controls for bill reminders (email + push). The settings are the
# person's, not the household's: one switch covers every household they belong
# to. The time of day is read in each household's own zone by the scheduler.
class BillRemindersController < ApplicationController
  include SettingsResponder

  # scope (mine | all, or the switch's only_mine) is the exception: which
  # bills, per household (Membership#bill_reminder_scope). Responsible
  # members by default.
  def update
    user = Current.user
    if scope_param
      if current_membership.update(bill_reminder_scope: scope_param)
        respond_setting "notifications", status_id, scope_notice
      else
        respond_setting "notifications", status_id, current_membership.errors.full_messages.to_sentence, ok: false
      end
    elsif user.update(reminder_params)
      respond_setting "notifications", status_id, reminder_notice
    else
      message = user.errors.full_messages.to_sentence
      user.restore_attributes
      respond_setting "notifications", status_id, message, ok: false
    end
  end

  # "Send me a test": one email and one push, no due date involved, no claim
  # rows, so the real schedule is untouched.
  def test
    BillReminders::Deliver.test(household: Current.household, user: Current.user)
    redirect_to settings_section_path("notifications", anchor: "bill-reminders"),
      notice: "Test sent. Check your email#{Current.user.web_push_subscriptions.exists? ? " and this device" : ""}.", status: :see_other
  end

  private
    # Which control on the Notifications page sent this (one form each).
    def status_id
      return "bill-reminders-scope" if scope_param
      return "bill-reminders-enabled" if params.key?(:enabled)
      return "bill-reminders-amounts" if params.key?(:show_amounts)
      "bill-reminders-when"
    end

    def reminder_params
      attrs = {}
      if params.key?(:enabled)
        on = ActiveModel::Type::Boolean.new.cast(params[:enabled])
        attrs[:bill_reminder_opted_out_at] = on ? nil : Time.current
      end
      if params.key?(:show_amounts)
        attrs[:bill_reminder_show_amounts] = ActiveModel::Type::Boolean.new.cast(params[:show_amounts])
      end
      attrs[:bill_reminder_days_before] = params[:days_before] if params[:days_before].present?
      attrs[:bill_reminder_at] = params[:at] if params[:at].present?
      attrs
    end

    def scope_param
      return ActiveModel::Type::Boolean.new.cast(params[:only_mine]) ? "mine" : "all" if params.key?(:only_mine)
      params[:scope].presence
    end

    def scope_notice
      current_membership.bill_reminder_scope == "mine" ? "Reminders for the bills you pay, and everyone's." : "Reminders for every bill in #{Current.household.name}."
    end

    def reminder_notice
      return "Bill reminders are off." unless Current.user.bill_reminders_subscribed?
      if params.key?(:show_amounts)
        return Current.user.bill_reminder_show_amounts ? "Amounts show in notifications." : "Amounts stay off the lock screen."
      end
      "Bill reminders saved: #{Current.user.reminder_offsets.map { |o| o.zero? ? "on the day" : "#{o} day#{o == 1 ? "" : "s"} before" }.to_sentence} at #{Current.user.bill_reminder_at}."
    end
end
