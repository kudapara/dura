class VisaMailer < ApplicationMailer
  # Security notice: a Muchiround Visa can now sign into this Dura account.
  # Visa-only accounts without a verified email have nowhere to send it.
  def linked(user)
    @user = user
    return unless user.reachable_by_email?

    mail to: user.email_address, subject: "Your Dura account is now linked to Muchiround Visa"
  end
end
