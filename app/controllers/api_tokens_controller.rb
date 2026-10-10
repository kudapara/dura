# Account screen: create an API token for an app or AI agent (docs/api.md).
# The token is shown once, on this response, and never stored in plain text.
# Revoking uses DevicesController#destroy like any other session.
class ApiTokensController < ApplicationController
  rate_limit to: 20, within: 1.hour, only: :create, with: -> { redirect_to account_path, alert: "Try again later." }

  def create
    @new_token = Session.issue_token!(user: Current.user, name: params.dig(:api_token, :name).presence || "API token", request: request)
    @sessions = Current.user.sessions.devices.order(created_at: :desc)
    @tokens = Current.user.sessions.api_tokens.order(created_at: :desc)
    response.headers["Cache-Control"] = "no-store"
    render "accounts/show", status: :created
  end
end
