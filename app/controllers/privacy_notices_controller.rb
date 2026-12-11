# Dismisses the "we updated our Privacy Notice" notice on the table (Legal
# D2: tell existing users about the change, never block them).
class PrivacyNoticesController < ApplicationController
  def destroy
    PrivacyNotice.dismiss!(Current.user)
    respond_to do |format|
      format.turbo_stream { render turbo_stream: turbo_stream.remove("privacy-notice") }
      format.html { redirect_to root_path, status: :see_other }
    end
  end
end
