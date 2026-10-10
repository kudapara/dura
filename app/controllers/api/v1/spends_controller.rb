module Api
  module V1
    # Record a spend. `envelope_id` is the budget it counts against;
    # `paid_from_envelope_id` is whose cash was handed over (defaults to the
    # same envelope; a different one creates an IOU).
    class SpendsController < HouseholdController
      def create
        budget_id = household.envelopes.find(params.require(:envelope_id)).id
        receipt = params[:receipt]
        if receipt.present? && !receipt.respond_to?(:content_type)
          raise Api::BadRequest, "receipt must be an image file (multipart/form-data)."
        end
        entry = Ledger::RecordSpend.call(
          household: household, user: Current.user, budget_envelope_id: budget_id,
          cash_envelope_id: envelope_id_param(:paid_from_envelope_id), amount_cents: require_cents!(:amount),
          note: params[:note], category: params[:category], receipt: receipt.presence, occurred_at: occurred_at_param
        )
        Receipts::ExtractJob.perform_later(entry.id) if entry.receipt.attached? && Rails.configuration.x.receipt_reading
        render_write(entry)
      end
    end
  end
end
