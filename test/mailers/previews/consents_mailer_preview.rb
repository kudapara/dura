# Preview all emails at http://localhost:3000/rails/mailers/consents_mailer
class ConsentsMailerPreview < ActionMailer::Preview
  def copy
    ConsentsMailer.copy(User.take, %w[core ai], Time.current)
  end
end
