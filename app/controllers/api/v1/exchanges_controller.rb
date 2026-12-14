module Api
  module V1
    # Change notes of one currency for another (multi-currency R6, R23-R24).
    # Both amounts are what changed hands. An agent never invents a rate: send
    # to_amount, or a rate the person gave ("30" = 30 to-units per from-unit),
    # which is turned into to_amount rounded half up.
    class ExchangesController < HouseholdController
      def create
        from = household.envelopes.find(params.require(:from_envelope_id))
        to = household.envelopes.find(params.require(:to_envelope_id))
        from_cents = require_cents!(:from_amount, minor_units: from.currency.minor_units)
        to_cents = cents_param(:to_amount, minor_units: to.currency.minor_units)
        if to_cents.nil?
          raise ActionController::ParameterMissing.new(:to_amount) if params[:rate].blank?
          to_cents = Ledger::Exchange.to_cents_at(params[:rate], from_cents: from_cents, from: from, to: to) ||
            raise(Api::BadRequest, "rate must be a positive number like 30 or 0.0333.")
        end
        entry = Ledger::Exchange.call(household: household, user: Current.user, from_id: from.id, to_id: to.id,
          from_cents: from_cents, to_cents: to_cents, fee_cents: cents_param(:fee, minor_units: from.currency.minor_units) || 0,
          note: params[:note], occurred_at: occurred_at_param)
        render_write(entry)
      end
    end
  end
end
