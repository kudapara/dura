# The link a push notification's "Snooze" action opens. No sign-in: the signed
# token names the one reminder row, expires in 3 days and stops working once
# it is used (the token embeds what it changes).
class BillReminderActionsController < ApplicationController
  allow_unauthenticated_access
  skip_household
  skip_consent_check

  def snooze
    reminder = BillReminder.snooze_for(params[:token])
    return head :not_found unless reminder

    @snoozed = reminder.snooze!
    @bill = reminder.bill_occurrence.bill
  end
end
