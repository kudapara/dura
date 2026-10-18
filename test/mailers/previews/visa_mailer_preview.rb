# Preview all emails at http://localhost:3000/rails/mailers/visa_mailer
class VisaMailerPreview < ActionMailer::Preview
  def linked
    VisaMailer.linked(User.take)
  end
end
