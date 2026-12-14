module Api
  module V1
    # Record a spend. `envelope_id` is the budget it counts against;
    # `paid_from_envelope_id` is whose cash was handed over (defaults to the
    # same envelope; a different one creates an IOU).
    class SpendsController < HouseholdController
      def create
        budget_id = household.envelopes.find(params.require(:envelope_id)).id
        # `receipt` (one file) and/or `receipts[]` (several), multipart.
        receipts = (Array(params[:receipts]) + Array(params[:receipt])).compact_blank
        if receipts.any? { |f| !f.respond_to?(:content_type) }
          raise Api::BadRequest, "receipt and receipts[] must be files: #{Receipts::Media::LABEL} (multipart/form-data)."
        end
        entry = Ledger::RecordSpend.call(
          household: household, user: Current.user, budget_envelope_id: budget_id,
          cash_envelope_id: envelope_id_param(:paid_from_envelope_id), amount_cents: require_cents!(:amount),
          note: params[:note], category: params[:category], receipts: receipts, occurred_at: occurred_at_param
        )
        Receipts::ExtractJob.perform_later(entry.id) if entry.receipts.attached? && Rails.configuration.x.receipt_reading
        render_write(entry)
      end
    end
  end
end
