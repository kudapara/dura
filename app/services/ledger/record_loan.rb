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
        @legs.each do |type, id, cents|
          if type == :envelope
            add_posting(entry, "Envelope", envelope!(id).id, cents)
          else
            add_posting(entry, "External", "loans", cents)
          end
        end
        save_and_apply!(entry)
      end
  end
end
