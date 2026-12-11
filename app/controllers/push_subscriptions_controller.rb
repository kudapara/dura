# One PWA install's push subscription. The browser gives us a capability URL
# and its keys after the person taps "Turn on" and allows notifications; this
# only stores them for that signed-in person.
class PushSubscriptionsController < ApplicationController
  def create
    subscription = WebPushSubscription.from_browser(Current.user, subscription_params, user_agent: request.user_agent)
    subscription.save!
    head :created
  rescue ActiveRecord::RecordNotUnique
    head :no_content
  rescue ActiveRecord::RecordInvalid
    head :unprocessable_entity
  end

  def destroy
    Current.user.web_push_subscriptions.where(endpoint_digest: Digest::SHA256.hexdigest(params[:endpoint].to_s)).delete_all
    head :no_content
  end

  private
    def subscription_params
      params.permit(:endpoint, keys: %i[p256dh auth]).to_h
    end
end
