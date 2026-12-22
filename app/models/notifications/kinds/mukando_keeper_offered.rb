module Notifications
  module Kinds
    # The keeper offered to hand the book to this member.
    class MukandoKeeperOffered < GroupKind
      self.key = "mukando_keeper_offered"
      self.category = "needs_you"
      self.actionable = true

      class << self
        def dedup_key(subject, params = {}) = "#{key}:#{subject.id}:#{params["offered_at"]}"
        def recipients(subject:, household:, actor:) = users_of(subject.keeper_offer)
      end

      def group = subject
      def visible? = subject.present?
      def still_true? = visible? && offered?
      def resolved? = !offered?
      def text = offered? ? "#{group.name}: you were asked to keep the book" : "The offer to keep #{group.name}'s book was answered"
      def path = routes.mukando_group_keeper_path(group)
      def push_title = "You were asked to keep the book"
      def push_body(amounts:) = "#{group.name} would like you to be its keeper."

      private
        # Still the same offer, still open, still to this person.
        def offered?
          subject.keeper_offer&.user_id == user.id && subject.keeper_offered_at&.to_i.to_s == params["offered_at"].to_s
        end
    end
  end
end
