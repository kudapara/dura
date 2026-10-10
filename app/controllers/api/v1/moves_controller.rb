module Api
  module V1
    # Physically moving notes between envelopes (including feeding the piggy).
    class MovesController < HouseholdController
      def create
        entry = Ledger::MoveCash.call(household: household, user: Current.user,
          from_id: household.envelopes.find(params.require(:from_envelope_id)).id,
          to_id: household.envelopes.find(params.require(:to_envelope_id)).id,
          amount_cents: require_cents!(:amount), note: params[:note], occurred_at: occurred_at_param)
        render_write(entry)
      end
    end
  end
end
