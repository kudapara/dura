# Waiting for me (R22–R24, M4): every entry across my groups that asks me
# to confirm or dispute it. People only: no API token or agent answers
# these on the web (M15); the session is a person's.
#
#   GET   /mukando/confirmations       the inbox
#   PATCH /mukando/confirmations/:id   decision=confirm, or decision=dispute
#                                      with a note saying what's wrong
module Mukando
  class ConfirmationsController < BaseController
    def index
      @waiting = Notices.waiting_for(Current.user).to_a
      @flagged = Notices.flagged_for(Current.user).to_a
    end

    def update
      confirmation = Notices.waiting_for(Current.user).find(params[:id])
      entry = confirmation.entry
      @group = entry.group
      if params[:decision] == "dispute"
        Decide.dispute(entry: entry, user: Current.user, note: params[:note])
        notice = "Disputed. #{group.keeper&.display_name || "The keeper"} will see what you said and put it right."
      else
        Decide.confirm(entry: entry, user: Current.user)
        notice = "Confirmed: #{entry.label}."
      end
      redirect_back_or_to mukando_confirmations_path, notice: notice, status: :see_other
    end
  end
end
