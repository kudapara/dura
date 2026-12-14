module Ledger
  # Physically moving notes between envelopes (including feeding the piggy).
  class MoveCash < Base
    # attributed_to_id: the member whose money this is, when someone else
    # records it (a partner's contribution to a goal). Must be a member of
    # the household; blank or the recorder means "mine" and stores nothing.
    def initialize(household:, user:, from_id:, to_id:, amount_cents:, note: nil, occurred_at: nil, attributed_to_id: nil)
      super(household:, user:)
      @from_id, @to_id, @amount_cents, @note, @occurred_at = from_id, to_id, amount_cents, note, occurred_at
      @attributed_to_id = attributed_to_id
    end

    private
      def kind = "move"

      def perform
        from = envelope!(@from_id)
        to = envelope!(@to_id)
        raise Ledger::Error, "Pick two different envelopes." if from.id == to.id
        positive_amount!(@amount_cents)
        # R15 (the piggy too) and R14 (a settle): same currency only.
        same_currency!(from, to)
        validate!(from, to)

        entry = new_entry(kind, note: @note, occurred_at: @occurred_at)
        entry.attributed_to_id = attributed_member_id
        add_posting(entry, "Envelope", from.id, -@amount_cents, currency: from.currency_code)
        add_posting(entry, "Envelope", to.id, @amount_cents, currency: to.currency_code)
        save_and_apply!(entry)
      end

      def validate!(_from, _to) = nil

      def attributed_member_id
        return nil if @attributed_to_id.blank? || @attributed_to_id.to_s == user.id.to_s
        member = household.memberships.find_by(user_id: @attributed_to_id.to_s)
        raise Ledger::Error, "Pick someone in this household." unless member
        member.user_id
      end
  end
end
