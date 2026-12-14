module Ledger
  # Forgive what one envelope owes another: cancel the IOU, in part or in full,
  # without moving cash. The creditor's notes were spent when the debt was
  # made, so its balance already carries the loss; this only records that the
  # claim is gone (docs/brainstorms/2026-12-03-envelope-iou-forgiveness-
  # requirements.md, R1-R7).
  class WriteOff < Base
    def initialize(household:, user:, debtor_id:, creditor_id:, amount_cents: nil, note: nil, occurred_at: nil)
      super(household:, user:)
      @debtor_id, @creditor_id, @amount_cents = debtor_id, creditor_id, amount_cents
      @note, @occurred_at = note, occurred_at
    end

    private
      def perform
        # Archiving is blocked while an IOU is open (Envelope#archive!), but
        # debts made before that rule can still name an archived envelope.
        debtor = envelope!(@debtor_id, allow_archived: true)
        creditor = envelope!(@creditor_id, allow_archived: true)
        raise Ledger::Error, "Pick two different envelopes." if debtor.id == creditor.id
        same_currency!(debtor, creditor)

        owed = Ious::Calculator.new(household).owed(debtor.id, creditor.id)
        raise Ledger::Error, "#{debtor.name} doesn't owe #{creditor.name} anything." unless owed.positive?

        @amount_cents = owed if @amount_cents.nil?
        positive_amount!(@amount_cents)
        if @amount_cents > owed
          raise Ledger::Error, "#{debtor.name} only owes #{creditor.name} #{household.format_money(owed)}."
        end

        entry = new_entry("write_off", note: @note, occurred_at: @occurred_at)
        entry.build_write_off(household: household, debtor_envelope: debtor, creditor_envelope: creditor,
          amount_cents: @amount_cents)
        save_and_apply!(entry)
      end

      # The entry has no postings, so Base#log would carry no accounts. Name the
      # pair instead; never the amount or the note (security F-1).
      def log(entry)
        w = entry.write_off
        Rails.logger.info({
          event: "ledger.write_off", household_id: household.id, entry_id: entry.id, kind: entry.kind,
          reversal_of: entry.reversed_entry_id, user_id: user.id,
          accounts: [ "Envelope:#{w.debtor_envelope_id}", "Envelope:#{w.creditor_envelope_id}" ]
        }.to_json)
      end
  end
end
