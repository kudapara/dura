module Api
  module V1
    # Electronic money swapped for cash and stuffed into envelopes.
    #   { funding_source_id, electronic, cash, splits: [{ envelope_id, amount }], note }
    # `cash` defaults to `electronic`; the difference is the exchange cost.
    # Splits must add up to the cash. `splits` may also be an object keyed by
    # envelope id: { "12": "50.00" }.
    class CashInsController < HouseholdController
      def create
        source_id = params[:funding_source_id].presence || household.funding_sources.active.first&.id
        raise Api::BadRequest, "Add a funding source first (POST funding_sources)." unless source_id
        electronic = cents_param(:electronic)
        cash = cents_param(:cash) || electronic
        raise ActionController::ParameterMissing.new(:cash) if cash.nil?

        entry = Ledger::RecordCashIn.call(household: household, user: Current.user,
          funding_source_id: household.funding_sources.find(source_id).id, electronic_cents: electronic || cash,
          cash_cents: cash, splits: splits, note: params[:note], occurred_at: occurred_at_param)
        render_write(entry)
      end

      private
        def splits
          raw = params.require(:splits)
          rows = if raw.is_a?(Array)
            raw.map { |r| [ r[:envelope_id], r ] }
          else
            raw.to_unsafe_h.map { |id, v| [ id, v.is_a?(Hash) ? v.with_indifferent_access : { amount: v } ] }
          end
          rows.each_with_object({}) do |(id, row), acc|
            envelope = household.envelopes.find(id)
            cents = cents_param(:amount, row) or raise(Api::BadRequest, "Each split needs an amount.")
            acc[envelope.id.to_s] = acc.fetch(envelope.id.to_s, 0) + cents
          end
        end
    end
  end
end
