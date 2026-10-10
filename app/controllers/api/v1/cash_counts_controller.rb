module Api
  module V1
    # Physical cash count. A match records the count only; a difference needs
    # a reason (forgot_spend, change_not_recorded, lost, found_extra, other)
    # and books an adjustment entry.
    class CashCountsController < HouseholdController
      def create
        envelope = household.envelopes.active.find(params.require(:envelope_id))
        count = Ledger::ReconcileCount.call(household: household, user: Current.user,
          envelope_id: envelope.id, counted_cents: require_cents!(:counted), reason: params[:reason])
        s = fresh_serializer
        data = { cash_count: s.cash_count(count), envelope: s.envelope(envelope.reload) }
        data[:entry] = s.entry(entry_scope.find(count.entry_id)) if count.entry_id
        render_data(data, status: :created)
      end
    end
  end
end
