module Notifications
  module Kinds
    # Contribution day in a savings group, for a member whose contribution
    # for that month has not been recorded yet (Notifications::Dates decides
    # who that is). The subject is her membership of the group.
    class MukandoContributionDue < GroupKind
      self.key = "mukando_contribution_due"
      self.category = "dates"
      self.toast = false

      class << self
        def dedup_key(subject, params = {}) = "#{key}:#{params["cycle_id"]}:#{params["month_index"]}:#{subject.id}"
        def recipients(subject:, household:, actor:) = users_of(subject)

        # Members with nothing recorded, confirmed or waiting, for the month.
        def owing(cycle, month_index)
          ::Mukando::CycleBook.new(cycle).month(month_index).missing_rows.select { |row| row.waiting_cents.zero? }.map(&:member)
        end
      end

      def group = subject&.group
      def visible? = subject.present? && group.present? && cycle.present?
      def still_true? = visible? && owing?
      def text = owing? ? "#{group.name}: your contribution for #{month_name} is due" : "#{group.name}: your contribution for #{month_name} is in"
      def push_title = "Your contribution is due"
      def push_body(amounts:) = "It is contribution day in #{group.name}."

      private
        def cycle = @cycle ||= group.cycles.find_by(id: params["cycle_id"])
        def month_index = params["month_index"].to_i
        def month_name = cycle.due_on(month_index).strftime("%B")
        def owing? = cycle.open? && self.class.owing(cycle, month_index).any? { |member| member.id == subject.id }
    end
  end
end
