# Account and security notices by email (Notifications::SecurityKind): a new
# sign-in, a new API token, a changed password, who joined or left a
# household. Every line is the kind's fixed text. There is no unsubscribe:
# these are always sent.
class SecurityMailer < ApplicationMailer
  def alert(notification)
    @user = notification.user
    return unless notification.visible? && !@user.disabled? && @user.reachable_by_email?

    presenter = notification.presenter
    @title = presenter.push_title
    @lines = presenter.email_lines
    @url = account_url
    mail to: @user.email_address, subject: @title
  end

  # To a person an owner removed from a household: they can no longer open it.
  def removed(user, household)
    @user = user
    return if user.disabled? || !user.reachable_by_email?

    @title = "You were removed from #{household.name}"
    @lines = [ "An owner removed you from the household #{household.name} in Dura. You can no longer see or record anything in it.",
               "Your own account, your private pocket and any other households are unchanged." ]
    @url = root_url
    mail to: user.email_address, subject: @title, template_name: "alert"
  end

  # Sent as the account closes to sign-in (the person is signed out, so this
  # is the only way left to tell them).
  def closure_requested(user)
    @user = user
    return unless user.reachable_by_email?

    @title = "Your Dura account is closing"
    @lines = [ "You asked to close your Dura account. It is closed to sign-in now and will be deleted within 30 days.",
               "If this was not you, reply to this email straight away." ]
    @url = nil
    mail to: user.email_address, subject: @title, template_name: "alert"
  end
end
