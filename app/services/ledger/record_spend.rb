module Ledger
  # A spend counts against the budget envelope but the physical cash comes out
  # of the cash envelope. When they differ, an IOU is derived (Ious::Calculator).
  class RecordSpend < Base
    def initialize(household:, user:, budget_envelope_id:, amount_cents:, cash_envelope_id: nil, note: nil,
                   category: nil, receipt: nil, receipts: nil, occurred_at: nil, receipt_scan: nil)
      super(household:, user:)
      @budget_envelope_id = budget_envelope_id
      @cash_envelope_id = cash_envelope_id.presence || budget_envelope_id
      @amount_cents = amount_cents
      @note = note
      @category = category.presence
      # Signed direct-upload ids, uploaded files or our own blobs (see
      # Receipts::Media). `receipt:` is the single-file form.
      @receipts = Array(receipts).compact_blank + Array(receipt.presence)
      @occurred_at = occurred_at
      @receipt_scan = receipt_scan
    end

    private
      def perform
        budget = envelope!(@budget_envelope_id, allow_piggy: false)
        cash = envelope!(@cash_envelope_id, allow_piggy: false)
        positive_amount!(@amount_cents)
        # D6 / R11: no cross-currency IOU. Paying across currencies is
        # exchange, then pay (Ledger::ExchangeThenSpend).
        if budget.currency_code != cash.currency_code
          raise Ledger::Error, "#{cash.name} holds #{cash.currency.name} and #{budget.name} is budgeted in " \
            "#{budget.currency.name}. Change the money first, then pay."
        end

        entry = new_entry("spend", note: @note, occurred_at: @occurred_at)
        add_posting(entry, "Envelope", cash.id, -@amount_cents, currency: cash.currency_code)
        add_posting(entry, "External", "expense", @amount_cents, currency: cash.currency_code)
        entry.build_spend(household: household, budget_envelope: budget, cash_envelope: cash,
          amount_cents: @amount_cents, category: @category, receipt_scan: @receipt_scan)
        entry.receipts.attach(Receipts::Media.attachables(@receipts)) if @receipts.any?
        save_and_apply!(entry)
      rescue Receipts::Media::Invalid => e
        raise Ledger::Error, e.message
      end
  end
end
