# Settings controls for bill reminders (email + push). The settings are the
# person's, not the household's: one switch covers every household they belong
# to. The time of day is read in each household's own zone by the scheduler.
class BillRemindersController < ApplicationController
  # scope (mine | all) is the exception: which bills, per household
  # (Membership#bill_reminder_scope). Responsible members by default.
  def update
    Current.user.update!(reminder_params)
    current_membership.update!(bill_reminder_scope: params[:scope]) if params[:scope].present?
    redirect_to settings_path(anchor: "bill-reminders"), notice: reminder_notice, status: :see_other
  rescue ActiveRecord::RecordInvalid => e
    redirect_to settings_path(anchor: "bill-reminders"), alert: e.record.errors.full_messages.to_sentence, status: :see_other
  end

  # "Send me a test": one email and one push, no due date involved, no claim
  # rows, so the real schedule is untouched.
  def test
    BillReminders::Deliver.test(household: Current.household, user: Current.user)
    redirect_to settings_path(anchor: "bill-reminders"),
      notice: "Test sent. Check your email#{Current.user.web_push_subscriptions.exists? ? " and this device" : ""}.", status: :see_other
  end

  private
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

    def reminder_notice
      return "Bill reminders are off." unless Current.user.bill_reminders_subscribed?
      "Bill reminders saved: #{Current.user.reminder_offsets.map { |o| o.zero? ? "on the day" : "#{o} day#{o == 1 ? "" : "s"} before" }.to_sentence} at #{Current.user.bill_reminder_at}."
    end
end
