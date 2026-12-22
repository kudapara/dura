module Api
  module V1
    # Issue, list and revoke API tokens. Tokens can also be created from the
    # account screen (web), which is the way to give one to an agent without
    # sharing a password.
    class TokensController < BaseController
      skip_before_action :authenticate!, only: :create
      # Signing in, listing and revoking tokens work before consent (no household records).
      skip_before_action :require_core_consent!
      rate_limit to: 10, within: 3.minutes, only: :create, name: "api-token-ip",
        with: -> { render_error(:too_many_requests, "rate_limited", "Too many sign-in attempts. Wait a few minutes.") }
      rate_limit to: 10, within: 15.minutes, only: :create, name: "api-token-email",
        by: -> { params[:email_address].to_s.strip.downcase },
        with: -> { render_error(:too_many_requests, "rate_limited", "Too many sign-in attempts. Wait a few minutes.") }

      # POST /api/v1/tokens { email_address, password, name }
      def create
        user = User.authenticate_by(email_address: params.require(:email_address).to_s, password: params.require(:password).to_s)
        return render_error(:unauthorized, "invalid_credentials", "Try another email address or password.") unless user

        token_session = Session.issue_token!(user: user, name: params[:name].presence || "API token", request: request)
        Notifications.publish(:api_token_created, subject: token_session)
        render_data(Api::Serializer.new.token(token_session, plain: token_session.token).merge(user: { id: user.id, first_name: user.display_name }),
          status: :created)
      end

      def index
        render_data(Current.user.sessions.api_tokens.order(created_at: :desc).map { |s| Api::Serializer.new.token(s) })
      end

      # DELETE /api/v1/tokens/current revokes the token making the request.
      def destroy
        target = params[:id] == "current" ? Current.session : Current.user.sessions.api_tokens.find(params[:id])
        target.destroy!
        head :no_content
      end
    end
  end
end
