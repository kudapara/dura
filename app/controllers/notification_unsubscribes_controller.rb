# One-click stop for the "something is waiting for you" email
# (NotificationsMailer). Same shape as DigestUnsubscribesController: no
# sign-in, the signed token names the user, GET changes nothing, POST also
# takes RFC 8058 one-click requests.
class NotificationUnsubscribesController < ApplicationController
  allow_unauthenticated_access
  skip_household
  skip_consent_check
  skip_forgery_protection only: :create

  def show
    @token = params[:token].to_s
    @user = find_user
    render status: (@user ? :ok : :not_found)
  end

  def create
    @user = find_user
    return render(:show, status: :not_found) unless @user

    preference = @user.notification_preferences.find_or_initialize_by(category: "needs_you")
    preference.update!(email: false)
    render :done
  end

  private
    def find_user
      User.find_by_token_for(:notification_unsubscribe, params[:token].to_s)
    end
end
