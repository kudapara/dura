module Api
  module V1
    # My savings groups and what a group's home shows (M14, R20, R32).
    #
    #   GET mukando/groups                  my groups (the cycle's rules, the pool)
    #   GET mukando/groups/:id              + members, this month, my position,
    #                                       where the money is, loans, waiting for me
    #   GET mukando/groups/:id/position     my position (R32) and my share-out line
    #   GET mukando/groups/:id/rotation     every month: recipient, pot, who paid;
    #                                       swaps waiting
    #
    # Starting a group, inviting, joining (the group consent, C-5) and starting
    # a cycle (the T-5 tick, C-2) happen on the web only: each needs a
    # person's own tick on Legal's words.
    class MukandoGroupsController < MukandoController
      before_action :set_group, except: :index

      def index
        groups = my_groups.includes(:keeper).order(:name).to_a
        data = groups.map do |g|
          Api::MukandoSerializer.new(g, g.member_for(Current.user)).group_brief(g.book)
        end
        render_data(data, meta: { count: data.size, waiting_for_you: ::Mukando::Notices.waiting_for(Current.user).count })
      end

      def show
        book = group.book
        cycle = group.open_cycle
        data = serializer.group_brief(book).merge(
          members: group.members.includes(:user).select { it.active? || it.settling_only? }.map { serializer.member_detail(it) },
          keeper_offer: group.keeper_offer && serializer.member(group.keeper_offer),
          locations: book.by_location.map { serializer.location(it) },
          waiting_for_you: ::Mukando::Notices.waiting_for(Current.user).where(mukando_entries: { group_id: group.id }).count,
          disputed: keeper? ? group.flagged_entries.count : nil
        )
        if cycle
          cycle_book = book.cycle(cycle)
          data[:this_month] = cycle.current_month_index && serializer.month(cycle_book.month(cycle.current_month_index))
          data[:position] = position_data(cycle, cycle_book)
          data[:loans] = cycle_book.loans.reject(&:void?).map { serializer.loan(it) }
          data[:lendable] = serializer.amount(:amount, [ cycle_book.lendable_cents, 0 ].max)
        end
        render_data(data)
      end

      def position
        cycle = group.open_cycle or raise ::Mukando::Error, "#{group.name} has no cycle running."
        data = position_data(cycle, group.book.cycle(cycle)) or raise ::Mukando::Error, "You aren't part of this cycle."
        render_data(data)
      end

      def rotation
        cycle = group.open_cycle or raise ::Mukando::Error, "#{group.name} has no cycle running."
        cycle_book = group.book.cycle(cycle)
        swaps = cycle.swaps.pending.includes(asked_by_member: :user, with_member: :user).order(:id)
        render_data({ cycle: serializer.cycle(cycle), months: cycle_book.months.map { serializer.month(it) },
                      swaps_waiting: swaps.map { serializer.swap(it) } })
      end

      private
        def position_data(cycle, cycle_book)
          return nil unless cycle.participant?(me)
          serializer.position(cycle_book.position(me), cycle_book.share_out.line_for(me))
        end
    end
  end
end
