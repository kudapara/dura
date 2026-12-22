module Notifications
  module Kinds
    # Another member asked to swap payout turns with this one.
    class MukandoSwapOffered < GroupKind
      self.key = "mukando_swap_offered"
      self.category = "needs_you"
      self.actionable = true

      def self.recipients(subject:, household:, actor:) = users_of(subject.with_member)

      def group = subject&.cycle&.group
      def visible? = subject.present? && group.present?
      def still_true? = visible? && subject.pending?
      def resolved? = !subject.pending?
      def text = resolved? ? "A turn swap in #{group.name} was answered" : "#{group.name}: #{subject.asked_by_member.display_name} asked to swap payout turns with you"
      def path = routes.mukando_group_rotation_path(group)
      def push_title = "A turn swap needs your answer"
      def push_body(amounts:) = "A member of #{group.name} asked to swap payout turns with you."
    end
  end
end
