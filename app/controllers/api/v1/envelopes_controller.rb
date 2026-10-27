module Api
  module V1
    class EnvelopesController < HouseholdController
      before_action :set_envelope, only: %i[show update destroy]

      # Raised (not rendered in the action) so Idempotent releases the key:
      # a stale or bad list wrote nothing and may be retried with the same key.
      rescue_from Envelopes::Arrange::Stale do |e|
        render_error(:conflict, "arrangement_stale", e.message, details: { envelope_ids: e.current_ids })
      end
      rescue_from Envelopes::Arrange::Invalid, with: ->(e) { render_error(:unprocessable_entity, "invalid_envelope_ids", e.message) }

      def index
        scope = params[:include_archived].to_s == "true" ? household.envelopes.ordered : household.envelopes.active.ordered
        render_data(scope.map { |e| serializer.envelope(e) })
      end

      def show
        entries = entry_scope.where(id: household.entries_touching(@envelope).live.select(:id)).newest_first.limit(10)
        render_data(serializer.envelope(@envelope).merge(recent_entries: entries.map { |e| serializer.entry(e) }))
      end

      def create
        count = household.envelopes.spendable.count
        envelope = household.envelopes.new({ emoji: "✉️", color: Envelope::COLORS[count % Envelope::COLORS.size] }.merge(envelope_attributes))
        envelope.save!
        render_data(fresh_serializer.envelope(envelope), status: :created)
      end

      def update
        @envelope.update!(envelope_attributes)
        render_data(fresh_serializer.envelope(@envelope))
      end

      # Archive. Only at a zero balance; history stays.
      def destroy
        @envelope.archive!
        render_data(fresh_serializer.envelope(@envelope))
      end

      # PUT /envelopes/order {"envelope_ids": [...]}: the full list of active
      # spendable envelopes, top to bottom. Same for everyone in the household.
      def arrange
        envelopes = Envelopes::Arrange.call(household: household, envelope_ids: params.fetch(:envelope_ids))
        s = fresh_serializer
        render_data(envelopes.map { |e| s.envelope(e) })
      end

      private
        def set_envelope
          @envelope = household.envelopes.find(params[:id])
        end

        def envelope_attributes
          attrs = params.permit(:name, :emoji, :color).to_h.symbolize_keys
          budget = cents_param(:monthly_budget)
          attrs[:monthly_budget_cents] = budget unless budget.nil?
          # group_id: one of this household's groups (another's is a 404), or
          # null / "" for no group.
          if params.key?(:group_id)
            attrs[:envelope_group_id] = params[:group_id].presence && household.envelope_groups.find(params[:group_id]).id
          end
          if @envelope&.piggy?
            goal = cents_param(:goal)
            attrs[:goal_cents] = goal unless goal.nil?
            attrs[:goal_name] = params[:goal_name] if params.key?(:goal_name)
          end
          attrs
        end
    end
  end
end
