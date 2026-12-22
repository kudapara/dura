module Notifications
  module Kinds
    # An entry in a savings group's book names this member and asks her to
    # confirm it. It waits under "Needs you" until she answers or the entry
    # is reversed.
    class MukandoConfirm < GroupKind
      self.key = "mukando_confirm"
      self.category = "needs_you"
      self.actionable = true

      def self.recipients(subject:, household:, actor:) = users_of(subject.member)

      def group = subject&.entry&.group
      def visible? = subject.present? && subject.entry.present? && group.present?
      def still_true? = visible? && subject.pending? && subject.entry.waiting?
      def resolved? = !subject.pending? || !subject.entry.waiting?
      def text = resolved? ? "You answered an entry in #{group.name}" : "#{group.name}: an entry is waiting for you to confirm"
      def path = routes.mukando_confirmations_path
      def push_title = "A savings group entry needs you"
      def push_body(amounts:) = "#{group.name} is waiting for you to confirm an entry."
    end
  end
end
