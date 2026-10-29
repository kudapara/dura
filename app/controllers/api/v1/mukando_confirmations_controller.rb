module Api
  module V1
    # Waiting for me (R22–R24, M4) across all my groups, and my answer.
    #
    #   GET  mukando/confirmations                 entries asking me to confirm;
    #                                              for a keeper, disputed entries too
    #   POST mukando/confirmations/:cid/confirm
    #   POST mukando/confirmations/:cid/dispute    { note } saying what's wrong
    #
    # People only (M15): a confirmation is the person's own word that money
    # moved. An agent never confirms or disputes on its own initiative; it
    # shows the person what is waiting and calls these only when she has
    # told it her answer for that entry.
    class MukandoConfirmationsController < MukandoController
      def index
        waiting = ::Mukando::Notices.waiting_for(Current.user).includes(:member, entry: [ :cycle, { confirmations: :member } ]).to_a
        flagged = ::Mukando::Notices.flagged_for(Current.user).includes(:cycle, :from_location, :to_location, :recorded_by_member).to_a
        data = {
          waiting_for_you: waiting.map { |c| Api::MukandoSerializer.new(c.entry.group, c.member).confirmation(c) },
          disputed_in_groups_you_keep: flagged.map do |e|
            s = Api::MukandoSerializer.new(e.group, e.group.keeper)
            { group: { id: e.group.id, name: e.group.name }, entry: s.entry(e, detail: true) }
          end
        }
        render_data(data, meta: { count: waiting.size + flagged.size })
      end

      def confirm
        decide { |entry| ::Mukando::Decide.confirm(entry: entry, user: Current.user) }
      end

      def dispute
        note = params.require(:note)
        decide { |entry| ::Mukando::Decide.dispute(entry: entry, user: Current.user, note: note) }
      end

      private
        def decide
          confirmation = ::Mukando::Notices.waiting_for(Current.user).find(params[:id])
          entry = confirmation.entry
          @group, @me = entry.group, confirmation.member
          yield entry
          entry = group.entries.includes(confirmations: :member).find(entry.id)
          render_data({ group: { id: group.id, name: group.name }, entry: serializer.entry(entry, detail: true) })
        end
    end
  end
end
