module Api
  module V1
    # Envelope groups (BRIEF R5-R8): named sections of the household's table,
    # the same for everyone in it. Like every household controller, groups load
    # only through the token user's household, so another household's group id
    # is a 404 and nothing is written.
    class EnvelopeGroupsController < HouseholdController
      before_action :set_group, only: %i[show update destroy]

      # Raised (not rendered in the action) so Idempotent releases the key:
      # a stale or bad arrangement wrote nothing and may be retried.
      rescue_from Envelopes::Arrange::Stale do |e|
        render_error(:conflict, "arrangement_stale", e.message, details: { envelope_ids: e.current_ids, group_ids: e.current_group_ids })
      end
      rescue_from Envelopes::Arrange::Invalid, with: ->(e) { render_error(:unprocessable_entity, "invalid_envelope_ids", e.message) }

      def index
        render_data(serializer.envelope_groups)
      end

      def show
        render_data(serializer.envelope_group(@group))
      end

      # New groups go last and start empty. Put envelopes in with
      # PATCH /envelopes/:id {group_id} or the full arrangement (order).
      def create
        group = household.envelope_groups.create!(name: params.require(:name))
        render_data(fresh_serializer.envelope_group(group), status: :created)
      end

      def update
        @group.update!(name: params.require(:name))
        render_data(fresh_serializer.envelope_group(@group))
      end

      # Deleting a group never deletes or archives envelopes: the ones in it
      # become ungrouped. The answer is the group as it was, plus those ids.
      def destroy
        data = serializer.envelope_group(@group)
        ungrouped = @group.envelopes.ids.sort
        @group.destroy!
        render_data(data.merge(deleted: true, ungrouped_envelope_ids: ungrouped))
      end

      # PUT /envelope_groups/order: the whole arrangement in one request.
      #   {"groups": [{"id": 3, "envelope_ids": [7, 2]}, ...], "ungrouped_envelope_ids": [5]}
      # Every group and every active envelope (not the piggy), once each.
      def arrange
        Envelopes::Arrange.call(household: household, groups: params.fetch(:groups),
          ungrouped_ids: params.fetch(:ungrouped_envelope_ids, []))
        render_data(fresh_serializer.arrangement)
      end

      private
        def set_group
          @group = household.envelope_groups.find(params[:id])
        end
    end
  end
end
