class InvitationsController < ApplicationController
  allow_unauthenticated_access only: %i[show accept]
  skip_household only: %i[show accept]
  # accept checks consent itself, after signing the invitee in (see accept).
  skip_consent_check only: :accept
  before_action :forbid_in_pocket!, only: :create
  before_action :require_owner!, only: :create
  before_action :set_invitation, only: %i[show accept]
  rate_limit to: 10, within: 3.minutes, only: :accept, with: -> { head :too_many_requests }
  # A link that was used, expired, cancelled or never existed: a page that says
  # so and what to do next, not an error (audit ERR-2).
  rescue_from ActiveRecord::RecordNotFound, with: :gone

  def create
    invitation = Current.household.invitations.new(email: params[:email], invited_by: Current.user)
    if invitation.save
      InvitationsMailer.invite(invitation).deliver_later
      redirect_to memberships_path, notice: "Invitation sent to #{invitation.email}."
    else
      redirect_to memberships_path, alert: "Enter a valid email address."
    end
  end

  # The emailed link is the partner's magic link: holding the token proves they
  # own the address, so accepting creates the user if needed and signs them in.
  def show
    @existing_user = User.find_by(email_address: @invitation.email)
  end

  def accept
    user = Current.user if authenticated?
    user ||= User.find_by(email_address: @invitation.email)
    user ||= User.create!(email_address: @invitation.email, first_name: params.require(:first_name),
      password: SecureRandom.base58(24))
    start_new_session_for(user) unless Current.user == user
    # Legal 5.5: nobody joins a household (no membership, no records) before
    # the core consent. The invitation stays open; after "Agree and continue"
    # they come back to it and accept with one more tap.
    unless user.core_consent?
      session[:return_to_after_consent] = invitation_path(@invitation.token)
      return redirect_to(consent_path)
    end
    @invitation.accept!(user)
    switch_household!(@invitation.household)
    redirect_to root_path, notice: "Welcome to #{@invitation.household.name}'s table."
  rescue ActionController::ParameterMissing, ActiveRecord::RecordInvalid
    @existing_user = nil
    @error = "Tell us your first name."
    render :show, status: :unprocessable_entity
  end

  private
    def gone
      return head(:not_found) unless action_name.in?(%w[show accept])
      render :gone, status: :not_found
    end

    def set_invitation
      @invitation = Invitation.find_pending!(params[:token])
    end
end
