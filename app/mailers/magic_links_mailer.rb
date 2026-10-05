class MagicLinksMailer < ApplicationMailer
  def sign_in(user)
    @user = user
    @token = user.generate_token_for(:magic_login)
    mail to: user.email_address, subject: "Your Dura sign-in link"
  end
end
