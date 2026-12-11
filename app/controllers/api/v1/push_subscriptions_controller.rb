module Api
  module V1
    # One PWA install's push subscription, registered from an app or script
    # that already holds the browser's PushSubscription. The endpoint is a
    # capability URL: it is never returned, only stored.
    class PushSubscriptionsController < BaseController
      def create
        subscription = WebPushSubscription.from_browser(Current.user, subscription_params, user_agent: request.user_agent)
        subscription.save!
        render_data({ registered: true, push_devices: Current.user.web_push_subscriptions.count }, status: :created)
      rescue ActiveRecord::RecordNotUnique
        render_data({ registered: true, push_devices: Current.user.web_push_subscriptions.count })
      end

      def destroy
        Current.user.web_push_subscriptions.where(endpoint_digest: Digest::SHA256.hexdigest(params[:endpoint].to_s)).delete_all
        render_data({ registered: false, push_devices: Current.user.web_push_subscriptions.count })
      end

      private
        def subscription_params
          permitted = params.permit(:endpoint, keys: %i[p256dh auth]).to_h
          permitted["keys"] = permitted["keys"].to_h if permitted["keys"]
          permitted
        end
    end
  end
end
