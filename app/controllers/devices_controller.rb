# Session revocation from the account screen (PRD §10).
class DevicesController < ApplicationController
  def destroy
    Current.user.sessions.find(params[:id]).destroy!
    redirect_to account_path, notice: "Signed out that device.", status: :see_other
  end
end
