module Api
  module V1
    # Bill reminders are the person's, not a household's: one switch covers
    # every household they belong to, and the time of day is read in each
    # household's own zone. `test` sends one email and one push now.
    class ReminderSettingsController < BaseController
      def show
        render_data(settings)
      end

      # scope (mine | all) is per household: send household_id with it.
      def update
        scope_membership = nil
        if params.key?(:scope)
          raise Api::BadRequest, "scope must be mine or all." unless Membership::SCOPES.include?(params[:scope].to_s)
          scope_membership = Current.user.memberships.find_by!(household_id: params.require(:household_id))
        end
        User.transaction do
          Current.user.update!(changes)
          scope_membership&.update!(bill_reminder_scope: params[:scope].to_s)
        end
        render_data(settings)
      end

      def test
        household = test_household
        raise ActiveRecord::RecordNotFound unless household

        BillReminders::Deliver.test(household: household, user: Current.user)
        render_data({ sent: true, channels: { email: Current.user.reachable_by_email?, push: Current.user.web_push_subscriptions.exists? } })
      end

      private
        def changes
          attrs = {}
          if params.key?(:enabled)
            attrs[:bill_reminder_opted_out_at] = ActiveModel::Type::Boolean.new.cast(params[:enabled]) ? nil : Time.current
          end
          attrs[:bill_reminder_days_before] = Integer(params[:days_before]) if params.key?(:days_before)
          attrs[:bill_reminder_at] = params[:at].to_s if params.key?(:at)
          if params.key?(:show_amounts)
            attrs[:bill_reminder_show_amounts] = ActiveModel::Type::Boolean.new.cast(params[:show_amounts])
          end
          attrs
        rescue ArgumentError
          raise Api::BadRequest, "days_before must be a whole number."
        end

        def settings
          {
            enabled: Current.user.bill_reminders_subscribed?,
            days_before: Current.user.bill_reminder_days_before,
            at: Current.user.bill_reminder_at,
            show_amounts: Current.user.bill_reminder_show_amounts,
            push_devices: Current.user.web_push_subscriptions.count,
            # Which bills, per household: "mine" (the ones you pay, and
            # everyone's) or "all".
            scopes: Current.user.memberships.order(:household_id).map { |m| { household_id: m.household_id, scope: m.bill_reminder_scope } },
            time_zone_note: "Each household's own time zone decides when #{Current.user.bill_reminder_at} is."
          }
        end

        # The test lists real due dates, so it needs one of the person's
        # households: ?household_id= or the first shared one.
        def test_household
          memberships = Current.user.memberships.includes(:household)
          if params[:household_id].present?
            memberships.find { |m| m.household_id == params[:household_id].to_i }&.household
          else
            (memberships.find { |m| !m.household.pocket? && !m.household.demo? } || memberships.first)&.household
          end
        end
    end
  end
end
