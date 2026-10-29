module Api
  module V1
    # Where the money is kept (K3, R28, R30, C-8).
    #
    #   GET  mukando/groups/:id/locations[?include_archived=true]
    #   POST mukando/groups/:id/locations            keeper: { holder_member_id, kind: cash|account, label }
    #   POST mukando/groups/:id/locations/:lid/archive   keeper: put away an empty place
    #
    # A label is a name like "Rudo — EcoCash" or "Chipo — CBZ …1234", never
    # an account, card or phone number or an email address (C-8): those are
    # refused with Legal's words.
    class MukandoLocationsController < MukandoController
      before_action :set_group
      before_action :require_keeper!, except: :index

      def index
        book = group.book
        archived = ActiveModel::Type::Boolean.new.cast(params[:include_archived])
        render_data(book.by_location(include_archived: archived).map { serializer.location(it) },
          meta: { **serializer.amount(:pool_total, book.pool_total_cents) })
      end

      def create
        location = ::Mukando::AddLocation.call(group: group, user: Current.user, holder_member_id: id_param(:holder_member_id),
          kind: params.require(:kind), label: params.require(:label))
        render_location(location, status: :created)
      end

      def archive
        location = ::Mukando::ArchiveLocation.call(group: group, user: Current.user, location_id: params[:id])
        render_location(location)
      end

      private
        def render_location(location, status: :ok)
          row = group.book.by_location(include_archived: true).find { it.first.id == location.id }
          render_data(serializer.location(row), status: status)
        end
    end
  end
end
