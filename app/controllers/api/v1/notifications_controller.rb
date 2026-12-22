module Api
  module V1
    # The person's inbox: what Dura has told them across every household and
    # savings group they belong to. Reading the list changes nothing; `read`
    # marks lines read, the same as opening the inbox in the app.
    class NotificationsController < BaseController
      def index
        rows = visible_rows
        rows = rows.select(&:unread?) if ActiveModel::Type::Boolean.new.cast(params[:unread])
        badge = Notifications.badge(Current.user)
        render_data(rows.map { |row| line(row) }, meta: { needs_you: badge.needs_you, unread: badge.unread })
      end

      # POST /notifications/read { ids: [...] }; no ids marks everything read.
      def read
        scope = Current.user.notifications.unread
        scope = scope.where(id: Array(params[:ids])) if params.key?(:ids)
        render_data({ read: scope.update_all(read_at: Time.current) })
      end

      private
        def visible_rows
          Current.user.notifications.known.newest_first.limit(100).includes(:subject, :actor, :household).select(&:visible?)
        end

        def line(row)
          { id: row.id, kind: row.kind, category: row.category, text: row.text, detail: row.detail, place: row.place,
            household_id: row.household_id, needs_you: row.needs_you?, unread: row.unread?,
            at: row.bumped_at.iso8601, url: open_notification_url(row) }
        end
    end
  end
end
