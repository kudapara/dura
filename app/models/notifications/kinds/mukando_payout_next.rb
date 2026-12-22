module Notifications
  module Kinds
    # A member's payout turn is the next one. Told on the contribution day
    # before hers, so she knows a month ahead.
    class MukandoPayoutNext < GroupKind
      self.key = "mukando_payout_next"
      self.category = "dates"
      self.toast = false

      class << self
        def dedup_key(subject, params = {}) = "#{key}:#{subject.cycle_id}:#{params["month_index"]}:#{subject.member_id}"
        def recipients(subject:, household:, actor:) = users_of(subject.member)
      end

      def group = subject&.cycle&.group
      def visible? = subject.present? && group.present?
      # A swap since then moved her turn: say nothing.
      def still_true? = visible? && subject.cycle.open? && subject.month_index == params["month_index"].to_i
      def text = "#{group.name}: your payout turn is next, on #{subject.due_on.strftime("%-d %B")}"
      def path = routes.mukando_group_rotation_path(group)
      def push_title = "Your payout turn is next"
      def push_body(amounts:) = "In #{group.name}, on #{subject.due_on.strftime("%-d %B")}."
    end
  end
end
