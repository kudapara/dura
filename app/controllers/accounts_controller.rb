# Settings > Account: profile, signing in, devices, API tokens. Drawn in the
# Settings frame (settings/show) so the index sits beside it from 960 px.
class AccountsController < ApplicationController
  include SettingsResponder

  def show
    load_account
    @section = "account"
    render "settings/show"
  end

  def update
    attrs = params.expect(user: %i[first_name sound_enabled])
    saved = Current.user.update(attrs)
    message = saved ? (attrs.key?(:first_name) ? "Saved. You're #{Current.user.first_name} at the table." : "Saved.") : Current.user.errors.full_messages.to_sentence
    Current.user.restore_attributes unless saved
    # The sound switch saves with fetch (sound_controller.js) and wants JSON.
    return head(saved ? :no_content : :unprocessable_entity) if request.format.json?
    respond_setting "account", "profile", message, ok: saved
  end

  private
    def load_account
      @sessions = Current.user.sessions.devices.order(Arel.sql("COALESCE(last_used_at, created_at) DESC"))
      @tokens = Current.user.sessions.api_tokens.order(created_at: :desc)
    end
end
