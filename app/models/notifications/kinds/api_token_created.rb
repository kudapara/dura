module Notifications
  module Kinds
    # An API token was created for the account: it can read and record
    # everything the person can.
    class ApiTokenCreated < PersonKind
      self.key = "api_token_created"

      def visible? = true
      def icon = "key"
      def text = "An API token was created for your account"
      def push_title = "An API token was created"
      def advice = "If this was you, there is nothing to do. If it was not, revoke the token in Settings and change your password."
      def email_lines = [ "A new API token was created for your Dura account. An app or agent holding it can read and record everything you can.", advice ]
    end
  end
end
