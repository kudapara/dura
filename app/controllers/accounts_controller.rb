class AccountsController < ApplicationController
  def show
    @sessions = Current.user.sessions.devices.order(created_at: :desc)
    @tokens = Current.user.sessions.api_tokens.order(created_at: :desc)
  end

  def update
    attrs = params.expect(user: %i[first_name sound_enabled])
    if Current.user.update(attrs)
      respond_to do |format|
        format.json { head :no_content }
        format.html { redirect_to account_path, notice: "Saved." }
      end
    else
      respond_to do |format|
        format.json { head :unprocessable_entity }
        format.html { redirect_to account_path, alert: Current.user.errors.full_messages.to_sentence }
      end
    end
  end
end
