module Ledger
  # Undo. Entries are immutable: write a mirror entry with negated postings and
  # mark the original voided. Both drop out of the default activity list.
  #
  # Allowances (Ledger::PayAllowance) undo as a pair: reversing the household
  # spend also reverses the cash-in it put in the recipient's private pocket,
  # in the same transaction. The pocket side can't undo its half on its own.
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
        guard_allowance_cash_in!(original)

        reversal = new_entry(original.kind, reversed_entry: original, occurred_at: Time.current)
        original.postings.each { |p| add_posting(reversal, p.account_type, p.account_id, -p.amount_cents) }
        save_and_apply!(reversal)
        original.update!(voided_at: Time.current)
        reverse_linked_allowance!(original)
        reversal
      end

      # Set on the pocket-side reversal that reverse_linked_allowance! runs.
      def as_allowance_link
        @allowance_link = true
        self
      end

      def guard_allowance_cash_in!(original)
        return if @allowance_link || original.kind != "cash_in"
        transfer = AllowanceTransfer.includes(:household).find_by(cash_in_entry_id: original.id)
        raise Ledger::Error, "This allowance came from #{transfer.household.name}. Undo it there." if transfer
      end

      # The pocket's cash-in is reversed as its owner, so the pocket's activity
      # stays theirs alone. Whatever goes wrong there, the household side gets
      # a generic message: nothing about the pocket leaks.
      def reverse_linked_allowance!(original)
        return unless original.kind == "spend"
        transfer = AllowanceTransfer.includes(:pocket, :recipient, :cash_in_entry).find_by(spend_entry_id: original.id)
        return if transfer.nil? || transfer.cash_in_entry.voided?
        Ledger::Reverse.new(household: transfer.pocket, user: transfer.recipient, entry_id: transfer.cash_in_entry_id)
          .send(:as_allowance_link).call
      rescue Ledger::Error, ActiveRecord::RecordNotFound, ActiveRecord::RecordInvalid
        raise Ledger::Error, "Couldn't undo the allowance. Nothing changed; try again."
      end
  end
end
