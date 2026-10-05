class ApplicationMailer < ActionMailer::Base
  default from: ENV.fetch("MAILER_FROM", "Kitchen Table <hello@example.com>")
  layout "mailer"
end
