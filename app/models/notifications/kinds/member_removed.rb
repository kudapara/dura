module Notifications
  module Kinds
    # A member left a household or was removed from it: its owners are told.
    # The membership is gone by then, so the row keeps the person's id.
    class MemberRemoved < SecurityKind
      self.key = "member_removed"

      class << self
        def dedup_key(subject, params = {}) = "#{key}:#{subject.id}:#{params["user_id"]}:#{params["at"]}"

        def recipients(subject:, household:, actor:)
          household.memberships.owners.includes(:user).map(&:user).reject(&:disabled?)
        end
      end

      def icon = "users-three"
      def text = "#{name} #{left? ? "left" : "was removed from"} #{household.name}"
      def path = routes.memberships_path
      def push_title = text
      def advice = "They can no longer see or record anything in this household."
      def email_lines = [ "#{text} in Dura.", advice ]

      private
        def left? = params["left"] == true
        def name = User.find_by(id: params["user_id"])&.display_name || "A member"
    end
  end
end
