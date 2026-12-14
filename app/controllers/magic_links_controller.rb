# Passwordless sign-in, mainly for partners who joined by invitation (PRD §3).
class MagicLinksController < ApplicationController
  allow_unauthenticated_access
  skip_household
  skip_consent_check
  rate_limit to: 5, within: 10.minutes, only: :create, with: -> { redirect_to new_session_path, alert: "Try again later." }

  def create
    if user = User.find_by(email_address: params[:email_address].to_s.strip.downcase)
      MagicLinksMailer.sign_in(user).deliver_later
    end
    flash[:link_sent] = true
    redirect_to new_session_path, notice: "If that email has an account, a sign-in link is on its way."
  end

  def show
    if (user = User.find_by_token_for(:magic_login, params[:token].to_s)) && !user.disabled?
      user.consume_magic_login!
      start_new_session_for user
      redirect_to after_authentication_url
    else
      redirect_to new_session_path, alert: "That sign-in link has expired. Ask for a new one."
    end
  end
end
