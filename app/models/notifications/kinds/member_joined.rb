module Notifications
  module Kinds
    # Someone joined a household: its owners are told.
    class MemberJoined < SecurityKind
      self.key = "member_joined"

      def self.recipients(subject:, household:, actor:)
        household.memberships.owners.includes(:user).map(&:user).reject(&:disabled?)
      end

      def icon = "users-three"
      def text = "#{name} joined #{household.name}"
      def path = routes.memberships_path
      def push_title = "#{name} joined #{household.name}"
      def advice = "They can now see and record everything in this household. If you did not expect them, remove them under Members."
      def email_lines = [ "#{name} joined your household #{household.name} in Dura.", advice ]

      private
        def name = subject.user.display_name
    end
  end
end
