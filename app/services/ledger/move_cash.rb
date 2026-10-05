module Ledger
  # Physically moving notes between envelopes (including feeding the piggy).
  class MoveCash < Base
    def initialize(household:, user:, from_id:, to_id:, amount_cents:, note: nil, occurred_at: nil)
      super(household:, user:)
      @from_id, @to_id, @amount_cents, @note, @occurred_at = from_id, to_id, amount_cents, note, occurred_at
    end

    private
      def kind = "move"

      def perform
        from = envelope!(@from_id)
        to = envelope!(@to_id)
        raise Ledger::Error, "Pick two different envelopes." if from.id == to.id
        positive_amount!(@amount_cents)
        validate!(from, to)

        entry = new_entry(kind, note: @note, occurred_at: @occurred_at)
        add_posting(entry, "Envelope", from.id, -@amount_cents)
        add_posting(entry, "Envelope", to.id, @amount_cents)
        save_and_apply!(entry)
      end

      def validate!(_from, _to) = nil
  end
end
