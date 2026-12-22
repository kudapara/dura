module Notifications
  module Kinds
    # The account was linked to Muchiround Visa. VisaMailer already sends the
    # email for this one.
    class VisaLinked < PersonKind
      self.key = "visa_linked"
      self.email = nil

      def self.dedup_key(subject, params = {}) = "#{key}:#{subject.id}:#{params["at"]}"

      def icon = "link-simple"
      def text = "Your account was linked to Muchiround Visa"
      def push_title = "Your Dura account was linked to Visa"
      def advice = "If this was you, there is nothing to do. If it was not, unlink it in Settings and change your password."
    end
  end
end
