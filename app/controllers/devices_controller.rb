# Session revocation from the account screen (PRD §10).
class DevicesController < ApplicationController
  def destroy
    revoked = Current.user.sessions.find(params[:id])
    revoked.destroy!
    redirect_to account_path, notice: revoked.api_token? ? "Token revoked." : "Signed out that device.", status: :see_other
  end
end
