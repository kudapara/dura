class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create ]
  skip_household
  skip_consent_check
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_session_path, alert: "Try again later." }

  def new
  end

  def create
    if (user = User.authenticate_by(params.permit(:email_address, :password))) && !user.disabled?
      start_new_session_for user
      redirect_to after_authentication_url
    else
      # Rendered, not redirected: the email stays in the field (and out of the
      # URL and logs), and the message sits under the password.
      @email = params[:email_address].to_s.strip
      @error = "That email and password don't match. Try again, or use a sign-in link."
      render :new, status: :unprocessable_entity
    end
  end

  def destroy
    # Signing out on a shared phone stops that phone's notifications for the
    # person leaving (Harvey 4.2): only this device's subscription, named by
    # the cookie set when it subscribed. Others are untouched.
    if (digest = cookies.signed[:push_endpoint_digest])
      Current.user&.web_push_subscriptions&.where(endpoint_digest: digest)&.delete_all
      cookies.delete(:push_endpoint_digest)
    end
    terminate_session
    redirect_to new_session_path, status: :see_other
  end
end
