class PasswordsController < ApplicationController
  allow_unauthenticated_access
  skip_household
  skip_consent_check
  before_action :set_user_by_token, only: %i[ edit update ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_password_path, alert: "Try again later." }

  def new
  end

  def create
    if user = User.find_by(email_address: params[:email_address])
      PasswordsMailer.reset(user).deliver_later
    end

    # Same answer whether or not the address has an account.
    flash[:reset_sent] = true
    redirect_to new_password_path
  end

  def edit
  end

  def update
    if @user.update(params.permit(:password, :password_confirmation))
      @user.sessions.destroy_all
      Notifications.publish(:password_changed, subject: @user, params: { at: Time.current.to_i.to_s })
      redirect_to new_session_path, notice: "Password changed. Sign in with the new one."
    else
      @error = @user.errors.full_messages.to_sentence.presence || "Passwords did not match."
      render :edit, status: :unprocessable_entity
    end
  end

  private
    def set_user_by_token
      @user = User.find_by_password_reset_token!(params[:token])
    rescue ActiveSupport::MessageVerifier::InvalidSignature
      redirect_to new_password_path, alert: "Password reset link is invalid or has expired."
    end
end
