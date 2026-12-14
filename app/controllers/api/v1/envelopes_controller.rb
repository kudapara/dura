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

      # ?owner=me|<user id> keeps the envelopes that member keeps;
      # ?owner=everyone the ones nobody keeps. A filter, not a permission.
      def index
        scope = params[:include_archived].to_s == "true" ? household.envelopes.ordered : household.envelopes.active.ordered
        scope = scope.includes(:owner)
        if params[:owner].to_s == "everyone"
          scope = scope.where(owner_id: nil)
        elsif params[:owner].present? && params[:owner].to_s != "all"
          scope = scope.owned_by(member_id_param(params[:owner]))
        end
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
        set_goal(envelope)
        render_data(fresh_serializer.envelope(envelope), status: :created)
      end

      def update
        @envelope.update!(envelope_attributes)
        set_goal(@envelope)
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
          attrs = params.permit(:name, :emoji, :color, :currency_code).to_h.symbolize_keys
          budget = cents_param(:monthly_budget)
          attrs[:monthly_budget_cents] = budget unless budget.nil?
          # group_id: one of this household's groups (another's is a 404), or
          # null / "" for no group.
          if params.key?(:group_id)
            attrs[:envelope_group_id] = params[:group_id].presence && household.envelope_groups.find(params[:group_id]).id
          end
          # owner_id: a member's user id or "me" (who keeps it), or null / ""
          # for everyone's. Another household's person is a 404.
          attrs[:owner_id] = member_id_param(params[:owner_id]) if params.key?(:owner_id)
          attrs
        end

        # Goal fields are optional and independent: only what was sent changes.
        # One goal per envelope; Goals::Set resets milestones on a new target
        # and restarts the plan line.
        def set_goal(envelope)
          keys = %i[goal goal_cents goal_name goal_due_on]
          return unless keys.any? { |k| params.key?(k) }

          target = params.key?(:goal) || params.key?(:goal_cents) ? (cents_param(:goal) || 0) : envelope.goal_cents
          due = if params.key?(:goal_due_on)
            params[:goal_due_on].presence
          elsif target.zero?
            nil # clearing the goal clears its date too
          else
            envelope.goal_due_on
          end
          if due.present? && !due.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/)
            raise Api::BadRequest, "goal_due_on must be a date like 2026-12-31."
          end
          Goals::Set.call(envelope,
            name: params.key?(:goal_name) ? params[:goal_name] : envelope.goal_name,
            target_cents: target,
            due_on: due)
          raise ActiveRecord::RecordInvalid, envelope if envelope.errors.any?

          Gamification::EvaluateJob.perform_later(household.id)
        end
    end
  end
end
