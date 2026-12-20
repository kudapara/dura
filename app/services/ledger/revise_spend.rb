module Ledger
  # Editing a spend = reverse + re-create, atomically (PRD §5.2).
  class ReviseSpend < Base
    def initialize(household:, user:, entry_id:, amount_cents:, note: nil)
      super(household:, user:)
      @entry_id, @amount_cents, @note = entry_id, amount_cents, note
    end

    private
      def perform
        original = household.entries.live.where(kind: "spend").find(@entry_id)
        spend = original.spend
        if AllowanceTransfer.exists?(spend_entry_id: original.id)
          raise Ledger::Error, "An allowance can't be edited. Undo it and pay it again."
        end
        positive_amount!(@amount_cents)
        Ledger::Reverse.new(household:, user:, entry_id: original.id).send(:silently).call
        revised = Ledger::RecordSpend.new(
          household:, user:,
          budget_envelope_id: spend.budget_envelope_id, cash_envelope_id: spend.cash_envelope_id,
          amount_cents: @amount_cents, note: @note.nil? ? original.note : @note, category: spend.category,
          receipts: original.receipts.blobs.to_a, occurred_at: original.occurred_at
        ).send(:silently).call
        # What was bought has not changed, only what it cost or the note.
        PurchaseLine.where(entry_id: original.id).update_all(entry_id: revised.id)
        revised
      end
  end
end
