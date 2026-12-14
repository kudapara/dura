module Ledger
  # One book's half of a loan movement (tmp/BRIEF-ledger.md): an entry of kind
  # "loan" with the given postings. Callers are the Loans::* services, which
  # write the loan_events link in the same transaction. Kind "loan" keeps these
  # out of spend, income, exchange cost and the piggy's "saved this month".
  #
  #   legs: [[:envelope, id, cents], [:loans, nil, cents], ...] summing to zero.
  class RecordLoan < Base
    def initialize(household:, user:, legs:, note: nil, occurred_at: nil)
      super(household:, user:)
      @legs, @note, @occurred_at = legs, note, occurred_at
    end

    private
      def perform
        entry = new_entry("loan", note: @note, occurred_at: @occurred_at)
        envelopes = @legs.select { it.first == :envelope }.to_h { |_, id, _| [ id, envelope!(id) ] }
        # A loan is in the currency of its envelope legs (R17: the piggy's).
        currency = envelopes.values.first&.currency_code || household.currency_code
        @legs.each do |type, id, cents|
          if type == :envelope
            add_posting(entry, "Envelope", envelopes[id].id, cents, currency: envelopes[id].currency_code)
          else
            add_posting(entry, "External", "loans", cents, currency: currency)
          end
        end
        save_and_apply!(entry)
      end
  end
end
