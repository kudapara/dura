# Accepting a mukando invite (M9, R19, R50; Legal C-4, C-5, 5.3). The
# emailed link is the proof the address is hers, the same as a household
# invitation, so it works for a brand-new Dura user: no household is made
# or needed.
#
#   GET    /mukando/join/:token           who invited her; then (signed in,
#                                         core consent given) the group
#                                         agreement, unticked
#   POST   /mukando/join/:token/continue  signs her in (making the account
#                                         from her first name if new), then
#                                         the core consent if she has none
#   POST   /mukando/join/:token           "Agree and join" (Mukando::Join:
#                                         version, time and IP; the invite
#                                         is deleted)
#   DELETE /mukando/join/:token           "Not now": the invite and her
#                                         email are deleted (C-4)
module Mukando
  class JoinsController < BaseController
    allow_unauthenticated_access only: %i[show continue destroy]
    # continue signs in first and then checks the core consent itself.
    skip_consent_check only: %i[continue destroy]
    before_action :set_invite, only: %i[show continue create]
    rate_limit to: 10, within: 3.minutes, only: :continue, with: -> { head :too_many_requests }

    def show
      @existing_user = User.find_by(email_address: @invite.email) unless authenticated?
      return unless authenticated?
      @already = @group.member_for(Current.user)
      @text = Mukando.consent_text(group_name: @group.name, keeper_name: @keeper_name)
    end

    def continue
      user = Current.user if authenticated?
      user ||= User.find_by(email_address: @invite.email)
      user ||= User.create!(email_address: @invite.email, first_name: params.require(:first_name), password: SecureRandom.base58(24))
      start_new_session_for(user) unless Current.user == user
      # Legal 5.5 / 5.3: the core agreement comes first, then the group's.
      session[:return_to_after_consent] = mukando_join_path(@invite.token) unless user.core_consent?
      redirect_to user.core_consent? ? mukando_join_path(@invite.token) : consent_path, status: :see_other
    rescue ActionController::ParameterMissing, ActiveRecord::RecordInvalid
      @error = "Tell us your first name."
      render :show, status: :unprocessable_entity
    end

    def create
      member = Join.call(token: @invite.token, user: Current.user, group_consent: params[:group_consent], ip: request.remote_ip)
      redirect_to mukando_group_path(member.group), notice: "Welcome to #{member.group.name}.", status: :see_other
    rescue Mukando::Error => e
      @error = e.message
      @text = Mukando.consent_text(group_name: @group.name, keeper_name: @keeper_name)
      render :show, status: :unprocessable_entity
    end

    def destroy
      DeclineInvite.call(token: params[:token])
      render :declined
    end

    private
      def set_invite
        @invite = Invite.live.includes(group: { keeper: :user }).find_by(token: params[:token].to_s)
        return render(:gone, status: :not_found) unless @invite
        @group = @invite.group
        @keeper_name = @group.keeper&.display_name.to_s
      end

      # No group context on these pages for the base error handler.
      def mukando_error(error)
        redirect_to mukando_root_path, alert: error.message, status: :see_other
      end
  end
end
