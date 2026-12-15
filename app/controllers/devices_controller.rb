# Session revocation from Settings > Account (PRD §10).
class DevicesController < ApplicationController
  def destroy
    revoked = Current.user.sessions.find(params[:id])
    revoked.destroy!
    redirect_to account_path(anchor: revoked.api_token? ? "api-tokens" : "devices"), status: :see_other,
      notice: revoked.api_token? ? "Token revoked." : "Signed out that device."
  end

  # "Sign out of all other devices": every browser session but this one.
  # API tokens are left alone; they have their own Revoke buttons.
  def others
    count = Current.user.sessions.devices.where.not(id: Current.session.id).destroy_all.size
    redirect_to account_path(anchor: "devices"), status: :see_other,
      notice: count.zero? ? "No other devices were signed in." : "Signed out of #{ActionController::Base.helpers.pluralize(count, "other device")}."
  end
end
