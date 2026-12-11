module Api
  module V1
    # Activity. Entries are immutable: "edit" a spend with PATCH (reverse +
    # re-create, so the id changes) and undo anything with POST .../reverse.
    class EntriesController < HouseholdController
      before_action :set_entry, only: %i[show update reverse]

      def index
        page, per_page = page_params
        rows = filtered(entry_scope).newest_first.offset((page - 1) * per_page).limit(per_page + 1).to_a
        more = rows.size > per_page
        render_data(rows.first(per_page).map { |e| serializer.entry(e) },
          meta: { page: page, per_page: per_page, next_page: more ? page + 1 : nil })
      end

      def show
        render_data(serializer.entry(@entry))
      end

      # Change a spend's amount and/or note (the entry is replaced, so the id
      # changes), or correct a move's, settle's or write-off's note in place.
      def update
        if @entry.kind == "spend"
          unless @entry.reversible?
            return render_error(:unprocessable_entity, "not_editable", "Only live spends can be edited. Undo it instead.")
          end
          amount = cents_param(:amount) || @entry.spend.amount_cents
          entry = Ledger::ReviseSpend.call(household: household, user: Current.user, entry_id: @entry.id,
            amount_cents: amount, note: params.key?(:note) ? params[:note].to_s : nil)
          Ledger::Broadcaster.new(household, actor: Current.user).broadcast
          render_write(entry, status: :ok, extra: { replaced_entry_id: @entry.id })
        elsif @entry.note_editable?
          return render_error(:unprocessable_entity, "invalid", "Give the note you want (an empty note clears it).") unless params.key?(:note)
          render_write(Ledger::EditNote.call(household: household, user: Current.user, entry_id: @entry.id,
            note: params[:note].to_s), status: :ok)
        else
          render_error(:unprocessable_entity, "not_editable",
            "Only a live spend's amount and note, or a move's, settle's or write-off's note, can be edited. Undo it instead.")
        end
      end

      def reverse
        reversal = Ledger::Reverse.call(household: household, user: Current.user, entry_id: @entry.id)
        render_write(reversal, extra: { reversed_entry_id: @entry.id })
      end

      private
        def set_entry
          @entry = entry_scope.find(params[:id])
        end

        def filtered(scope)
          scope = scope.live unless params[:include_undone].to_s == "true"
          scope = scope.where(kind: params[:kind]) if params[:kind].in?(Entry::KINDS)
          if params[:member_id].present?
            scope = scope.where(created_by_id: household.memberships.where(user_id: params[:member_id]).select(:user_id))
          end
          if params[:envelope_id].present?
            envelope = household.envelopes.find(params[:envelope_id])
            scope = scope.where(id: household.entries_touching(envelope).select(:id))
          end
          if params[:month].present?
            raise Api::BadRequest, "month must look like 2026-10." unless params[:month].to_s.match?(/\A\d{4}-\d{2}\z/)
            y, m = params[:month].split("-").map(&:to_i)
            scope = scope.where(occurred_at: household.month_range(household.zone.local(y, m, household.month_start_day) + 1.hour))
          end
          scope = scope.where(occurred_at: time_param(:since)..) if params[:since].present?
          scope = scope.where(occurred_at: ...time_param(:until)) if params[:until].present?
          scope
        end

        def time_param(key)
          raw = params[key].to_s
          if raw.match?(/\A\d{4}-\d{2}-\d{2}\z/)
            d = Date.iso8601(raw)
            household.zone.local(d.year, d.month, d.day)
          else
            Time.iso8601(raw)
          end
        rescue ArgumentError, Date::Error
          raise Api::BadRequest, "#{key} must be ISO 8601, like 2026-10-01."
        end
    end
  end
end
