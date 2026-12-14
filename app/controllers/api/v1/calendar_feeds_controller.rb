module Api
  module V1
    # The private calendar feed URL for one membership: bills as all-day
    # events. The URL is a credential (anyone with it can read the bills), so
    # it is only ever returned to the member herself.
    class CalendarFeedsController < HouseholdController
      def show
        membership.ensure_calendar_feed_token!
        render_data(feed)
      end

      # show_amounts and/or scope ("mine": only the bills this member pays).
      def update
        changes = {}
        changes[:calendar_show_amounts] = ActiveModel::Type::Boolean.new.cast(params[:show_amounts]) if params.key?(:show_amounts)
        if params.key?(:scope)
          raise Api::BadRequest, "scope must be mine or all." unless Membership::SCOPES.include?(params[:scope].to_s)
          changes[:calendar_scope] = params[:scope].to_s
        end
        membership.update!(changes)
        render_data(feed)
      end

      def rotate
        membership.regenerate_calendar_feed_token!
        render_data(feed)
      end

      def revoke
        membership.revoke_calendar_feed!
        render_data(feed)
      end

      private
        def feed
          {
            active: membership.calendar_feed_active?,
            show_amounts: membership.calendar_show_amounts,
            scope: membership.calendar_scope,
            url: membership.calendar_feed_active? ?
              calendar_feed_file_url(token: "#{membership.calendar_feed_token_param}.ics", host: request.base_url) : nil
          }
        end
    end
  end
end
