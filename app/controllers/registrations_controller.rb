class RegistrationsController < ApplicationController
  allow_unauthenticated_access
  skip_household
  skip_consent_check
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_registration_path, alert: "Try again later." }

  def new
    @user = User.new
  end

  def create
    @user = User.new(params.expect(user: %i[first_name email_address password]))
    if @user.save
      start_new_session_for @user
      redirect_to new_household_path
    else
      render :new, status: :unprocessable_entity
    end
  end
end
