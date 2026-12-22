module Notifications
  # Account and security notices. No switch turns them off, quiet hours do
  # not hold them, seeing one in the app does not stop the push to the
  # person's other devices, and each also goes by email (SecurityMailer).
  #
  # A kind about the person's own account has no household (scope :person);
  # one about who is in a household keeps the usual household scope.
  class SecurityKind < Kind
    self.category = "security"
    self.mandatory = true
    self.email = :always
    self.wait = 20.seconds
    self.ttl = 2.days
    self.urgency = "high"
    self.toast = false

    def icon = "shield-check"
    def path = routes.account_path
    def push_body(amounts:) = advice

    # The lines of the email, after the title. Fixed text only.
    def email_lines = [ advice ]
    def advice = "If this was you, there is nothing to do. If it was not, change your password and sign out your other devices in Settings."
  end
end
