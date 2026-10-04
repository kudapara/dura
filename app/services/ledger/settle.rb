module Ledger
  # Square up an IOU: the debtor (budget envelope that borrowed) hands notes back
  # to the creditor (envelope whose cash was used). Capped at the IOU amount.
  class Settle < MoveCash
    def initialize(household:, user:, debtor_id:, creditor_id:, amount_cents: nil, note: nil, occurred_at: nil)
      super(household:, user:, from_id: debtor_id, to_id: creditor_id, amount_cents: amount_cents, note: note, occurred_at: occurred_at)
    end

    private
      def kind = "settle"

      def perform
        if @amount_cents.nil? && @from_id.present? && @to_id.present?
          @amount_cents = Ious::Calculator.new(household).owed(@from_id, @to_id)
        end
        super
      end

      def validate!(from, to)
        owed = Ious::Calculator.new(household).owed(from.id, to.id)
        raise Ledger::Error, "#{from.name} doesn't owe #{to.name} anything." unless owed.positive?
        if @amount_cents > owed
          raise Ledger::Error, "#{from.name} only owes #{to.name} #{household.format_money(owed)}."
        end
      end
  end
end
