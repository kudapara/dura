module Api
  module V1
    # What Dura may send to the person's phone. Like bill reminders these are
    # the person's own, not a household's; `level` is the exception and takes
    # a household_id or a group_id.
    class NotificationSettingsController < BaseController
      def show
        render_data(Notifications::Settings.new(Current.user).to_h)
      end

      def update
        changes = params.permit(*Notifications::Settings::KEYS).to_h
        render_data(Notifications::Settings.new(Current.user).update(changes))
      rescue Notifications::Settings::Invalid => e
        raise Api::BadRequest, e.message
      end
    end
  end
end
