module Api
  module V1
    # Physically moving notes between envelopes (including feeding the piggy).
    # attributed_to_member_id (optional): whose money it was, for savings-goal
    # contributions; defaults to the token's member.
    class MovesController < HouseholdController
      def create
        entry = Ledger::MoveCash.call(household: household, user: Current.user,
          from_id: household.envelopes.find(params.require(:from_envelope_id)).id,
          to_id: household.envelopes.find(params.require(:to_envelope_id)).id,
          amount_cents: require_cents!(:amount), note: params[:note], occurred_at: occurred_at_param,
          attributed_to_id: params[:attributed_to_member_id])
        render_write(entry)
      end
    end
  end
end
