# Settings > Appearance: accent, light/dark, reduced motion and sound for the
# signed-in user. Like the table style, these follow the user into every
# household and never change what other members see. The page shows a change
# at once (appearance_controller.js); this saves it. Without JavaScript the
# form posts and redirects back to Settings.
class AppearancesController < ApplicationController
  def update
    user = Current.user
    attrs = params.expect(user: %i[accent appearance motion sound_enabled])
    saved = user.update(attrs)
    user.restore_attributes unless saved

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.update("appearance-status",
          partial: "settings/appearance_status", locals: { saved: saved, user: user }),
          status: saved ? :ok : :unprocessable_entity
      end
      format.html do
        if saved
          redirect_to settings_path(anchor: "appearance"), notice: "Appearance saved.", status: :see_other
        else
          redirect_to settings_path(anchor: "appearance"), alert: user.errors.full_messages.to_sentence, status: :see_other
        end
      end
    end
  end
end
