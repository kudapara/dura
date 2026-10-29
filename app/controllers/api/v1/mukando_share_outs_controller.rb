module Api
  module V1
    # The share-out (F5, R27, R42, R43, M8, M19).
    #
    #   GET  mukando/groups/:id/share_out            every line and how it is made
    #                                                up: if the cycle ended today
    #                                                while it runs, the final lines
    #                                                once it has closed
    #   POST mukando/groups/:id/share_out/finalise   keeper: final; the cycle closes
    #                                                and each member confirms what
    #                                                she received (people only)
    #
    # A line below zero ("still owes") blocks finalising until she pays, or a
    # write-off (POST entries kind=write_off) is agreed by the members who bear it.
    # Nothing about a debt is automated.
    class MukandoShareOutsController < MukandoController
      before_action :set_group
      before_action :require_keeper!, only: :finalise

      def show
        render_data(share_out_data)
      end

      def finalise
        ::Mukando::FinaliseShareOut.call(group: group, user: Current.user)
        group.reload
        @serializer = nil
        render_data(share_out_data)
      end

      private
        def share_out_data
          cycle = group.open_cycle
          if cycle
            cycle_book = group.book.cycle(cycle)
            share_out = cycle_book.share_out
            {
              cycle: cycle.number, final: false, ready: group.today >= cycle.ends_on, ends_on: cycle.ends_on.iso8601,
              **serializer.amount(:charges_earned, share_out.interest_cents),
              lines: share_out.lines.map { serializer.share_out_line(it) },
              write_offs: share_out.write_offs.map { serializer.entry(it) },
              entries_waiting: group.book.waiting.size,
              you_can: { finalise: keeper? && group.today >= cycle.ends_on && share_out.owing_lines.none? && group.book.waiting.none? }
            }
          else
            closed = group.cycles.reorder(number: :desc).find_by(status: "closed")
            raise ::Mukando::Error, "#{group.name} has no share-out yet: it is worked out once a cycle starts." unless closed&.share_out
            paid = closed.entries.standing.where(kind: "share_out").includes(:member, :from_location, :to_location,
              :recorded_by_member, :cycle, confirmations: :member)
            {
              cycle: closed.number, final: true, finalised_on: closed.share_out["finalised_on"],
              **serializer.amount(:charges_earned, closed.share_out["interest_cents"].to_i),
              lines: Array(closed.share_out["lines"]).map { serializer.share_out_line(it) },
              payments: paid.map { serializer.entry(it) }
            }
          end
        end
    end
  end
end
