module Api
  module V1
    # Square up an IOU. Omit the amount to settle all of it.
    class SettlementsController < HouseholdController
      def create
        entry = Ledger::Settle.call(household: household, user: Current.user,
          debtor_id: household.envelopes.find(params.require(:debtor_envelope_id)).id,
          creditor_id: household.envelopes.find(params.require(:creditor_envelope_id)).id,
          amount_cents: cents_param(:amount), note: params[:note])
        render_write(entry, extra: { ious: serializer.ious })
      end
    end
  end
end
