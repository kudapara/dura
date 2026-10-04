module Ledger
  # Undo. Entries are immutable: write a mirror entry with negated postings and
  # mark the original voided. Both drop out of the default activity list.
  class Reverse < Base
    def initialize(household:, user:, entry_id:)
      super(household:, user:)
      @entry_id = entry_id
    end

    private
      def perform
        original = household.entries.lock.find(@entry_id)
        raise Ledger::Error, "That entry was already undone." if original.voided?
        raise Ledger::Error, "An undo can't be undone. Record it again instead." if original.reversal?

        reversal = new_entry(original.kind, reversed_entry: original, occurred_at: Time.current)
        original.postings.each { |p| add_posting(reversal, p.account_type, p.account_id, -p.amount_cents) }
        save_and_apply!(reversal)
        original.update!(voided_at: Time.current)
        reversal
      end
  end
end
