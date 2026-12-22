# One email for something that has waited on a person for a day when no phone
# could be told (Notifications::FallbackJob). It says what waits, in the same
# words as the inbox, and links to it. A person can stop these in Settings or
# from the link in the email.
class NotificationsMailer < ApplicationMailer
  def waiting(notification)
    @user = notification.user
    return unless notification.needs_you? && !@user.disabled? && @user.reachable_by_email?

    @text = notification.text
    @place = notification.place
    @url = open_notification_url(notification, from: "email")
    @unsubscribe_url = notification_unsubscribe_url(token: @user.generate_token_for(:notification_unsubscribe))
    headers["List-Unsubscribe"] = "<#{@unsubscribe_url}>"
    headers["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click"
    mail to: @user.email_address, subject: "Waiting for you in Dura: #{notification.presenter.push_title}"
  end
end
