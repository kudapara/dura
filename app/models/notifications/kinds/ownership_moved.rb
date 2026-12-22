module Notifications
  module Kinds
    # A household's ownership moved to another member: the new owner and any
    # other owner are told.
    class OwnershipMoved < SecurityKind
      self.key = "ownership_moved"

      class << self
        def dedup_key(subject, params = {}) = "#{key}:#{subject.id}:#{params["at"]}"

        def recipients(subject:, household:, actor:)
          household.memberships.owners.includes(:user).map(&:user).reject(&:disabled?)
        end
      end

      def icon = "users-three"
      def text = mine? ? "You are now the owner of #{household.name}" : "#{subject.user.display_name} is now the owner of #{household.name}"
      def path = routes.memberships_path
      def push_title = text
      def advice = "The owner manages members and can delete the household."
      def email_lines = [ "#{text} in Dura.", advice ]

      private
        def mine? = subject.user_id == user.id
    end
  end
end
