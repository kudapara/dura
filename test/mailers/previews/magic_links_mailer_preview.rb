# Preview at /rails/mailers. Built from the dev database; nothing is saved.
class MagicLinksMailerPreview < ActionMailer::Preview
  def sign_in
    MagicLinksMailer.sign_in(User.first)
  end
end
