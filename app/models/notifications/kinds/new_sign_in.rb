module Notifications
  module Kinds
    # Someone signed in to the account from a browser Dura had not seen this
    # person use before.
    class NewSignIn < PersonKind
      self.key = "new_sign_in"

      # The line outlives the session it was about.
      def visible? = true
      def icon = "device-mobile"
      def text = "New sign-in to your account"
      def detail = nil
      def push_title = "New sign-in to your Dura account"
      def email_lines = [ "Someone signed in to your Dura account from a browser we had not seen you use before.", advice ]
    end
  end
end
