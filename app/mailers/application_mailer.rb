class ApplicationMailer < ActionMailer::Base
  default from: ENV.fetch("MAILER_FROM", "Dura <hello@example.com>")
  layout "mailer"
  helper EmailHelper
end
