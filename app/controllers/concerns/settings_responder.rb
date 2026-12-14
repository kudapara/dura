# One reply for every control on a Settings page. A switch or field saves in
# the background (autosubmit), so the Turbo Stream answer only updates the
# small status line beside it: "Saved" and what is true now. Without
# JavaScript the form posts normally and the page comes back with a flash.
#
#   respond_setting "notifications", "weekly-email", "Weekly email is on."
module SettingsResponder
  extend ActiveSupport::Concern

  private
    def respond_setting(section, id, message, ok: true, path: nil)
      respond_to do |format|
        format.turbo_stream do
          render turbo_stream: turbo_stream.update("#{id}-status", partial: "settings/status",
            locals: { message: message, ok: ok }), status: ok ? :ok : :unprocessable_entity
        end
        format.html do
          target = path || helpers.settings_page_path(section, anchor: id)
          redirect_to target, status: :see_other, **(ok ? { notice: message } : { alert: message })
        end
      end
    end
end
