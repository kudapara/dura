module Ledger
  # Physical cash count. A match records a CashCount and nothing else. A
  # difference needs a reason and books an adjustment entry:
  #   envelope ±difference, external:adjustment ∓difference.
  # Returns the CashCount.
  class ReconcileCount < Base
    def initialize(household:, user:, envelope_id:, counted_cents:, reason: nil)
      super(household:, user:)
      @envelope_id, @counted_cents, @reason = envelope_id, counted_cents, reason.presence
    end

    def call
      count = ApplicationRecord.transaction { perform }
      after_commit(count.entry) if count.entry && broadcast?
      ActiveRecord.after_all_transactions_commit { Gamification::EvaluateJob.perform_later(household.id) } if count.entry.nil?
      count
    end

    private
      def perform
        envelope = envelope!(@envelope_id)
        raise Ledger::Error, "Enter the amount you counted." unless @counted_cents.is_a?(Integer)
        raise Ledger::Error, "A count can't be negative." if @counted_cents.negative?

        envelope.lock!
        expected = envelope.balance_cents
        difference = @counted_cents - expected
        count = household.cash_counts.new(envelope: envelope, counted_cents: @counted_cents,
          expected_cents: expected, counted_by: user)
        return count.tap(&:save!) if difference.zero?

        raise Ledger::Error, "Pick a reason for the difference." unless CashCount::REASONS.key?(@reason)
        entry = new_entry("adjustment", note: "Cash count: #{CashCount::REASONS[@reason]}")
        add_posting(entry, "Envelope", envelope.id, difference, currency: envelope.currency_code)
        add_posting(entry, "External", "adjustment", -difference, currency: envelope.currency_code)
        save_and_apply!(entry)
        count.update!(entry: entry, reason: @reason)
        count
      end
  end
end
