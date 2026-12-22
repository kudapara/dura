module Notifications
  module Kinds
    # A member disputed an entry: the keeper is told, since only the keeper
    # can reverse it and record it again.
    class MukandoDisputed < GroupKind
      self.key = "mukando_disputed"
      self.category = "needs_you"
      self.actionable = true

      def self.recipients(subject:, household:, actor:) = users_of(subject.group.keeper)

      def group = subject&.group
      def visible? = subject.present? && group.present?
      def still_true? = visible? && subject.disputed?
      def resolved? = !subject.disputed?
      def text = resolved? ? "A disputed entry in #{group.name} was dealt with" : "#{group.name}: an entry was disputed"
      def push_title = "An entry was disputed"
      def push_body(amounts:) = "#{group.name} needs its keeper to look at an entry."
    end
  end
end
