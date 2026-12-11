# One PWA install's push subscription. The browser gives us a capability URL
# and its keys after the person taps "Turn on" and allows notifications; this
# only stores them for that signed-in person.
class PushSubscriptionsController < ApplicationController
  def create
    subscription = WebPushSubscription.from_browser(Current.user, subscription_params, user_agent: request.user_agent)
    subscription.save!
    remember_device(subscription)
    head :created
  rescue ActiveRecord::RecordNotUnique
    # One browser subscription per device (the endpoint is unique). On a
    # shared phone the next person's subscribe returns the SAME endpoint, so
    # the row must move to them: swallowing this left the previous person's
    # notifications arriving and the new person silently unsubscribed.
    existing = WebPushSubscription.find_by(endpoint_digest: Digest::SHA256.hexdigest(subscription_params[:endpoint].to_s))
    if existing
      existing.update!(user: Current.user, p256dh: subscription_params.dig(:keys, :p256dh) || existing.p256dh,
        auth: subscription_params.dig(:keys, :auth) || existing.auth, user_agent: request.user_agent.to_s.truncate(200))
      remember_device(existing)
      head :created
    else
      head :no_content
    end
  rescue ActiveRecord::RecordInvalid
    head :unprocessable_entity
  end

  def destroy
    endpoint_digest = Digest::SHA256.hexdigest(params[:endpoint].to_s)
    Current.user.web_push_subscriptions.where(endpoint_digest: endpoint_digest).delete_all
    cookies.delete(:push_endpoint_digest) if cookies.signed[:push_endpoint_digest] == endpoint_digest
    head :no_content
  end

  private
    # Which device this is, so signing out on it can drop its subscription
    # without touching the person's other devices.
    def remember_device(subscription)
      cookies.permanent.signed[:push_endpoint_digest] = subscription.endpoint_digest
    end

    def subscription_params
      params.permit(:endpoint, keys: %i[p256dh auth]).to_h
    end
end
