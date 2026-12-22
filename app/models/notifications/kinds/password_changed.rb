module Notifications
  module Kinds
    # The account's password was changed through a reset link.
    class PasswordChanged < PersonKind
      self.key = "password_changed"

      def self.dedup_key(subject, params = {}) = "#{key}:#{subject.id}:#{params["at"]}"

      def icon = "lock-simple"
      def text = "Your password was changed"
      def push_title = "Your Dura password was changed"
      def advice = "If this was you, there is nothing to do. If it was not, reset your password now from the sign-in page."
      def email_lines = [ "The password for your Dura account was changed, and every device was signed out.", advice ]
    end
  end
end
