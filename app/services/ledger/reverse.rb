module Ledger
  # Undo. Entries are immutable: write a mirror entry with negated postings and
  # mark the original voided. Both drop out of the default activity list.
  #
  # Allowances (Ledger::PayAllowance) undo as a pair: reversing the household
  # spend also reverses the cash-in it put in the recipient's private pocket,
  # in the same transaction. The pocket side can't undo its half on its own.
  #
  # Loans (tmp/BRIEF-ledger.md, N11): undoing a repayment from either book
  # undoes the other half too and reopens the instalment (and the loan, if it
  # had closed). A payout can be undone only from the household, only while
  # nothing has been repaid or forgiven, and undoing it cancels the loan.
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
        loan_event = guard_loan!(original)

        reversal = new_entry(original.kind, reversed_entry: original, occurred_at: Time.current)
        original.postings.each { |p| add_posting(reversal, p.account_type, p.account_id, -p.amount_cents, currency: p.currency_code) }
        save_and_apply!(reversal)
        original.update!(voided_at: Time.current)
        reverse_linked_allowance!(original)
        undo_loan_link!(original, loan_event) if loan_event
        reversal
      end

      # Set on the pocket-side reversal that reverse_linked_allowance! runs.
      def as_allowance_link
        @allowance_link = true
        self
      end

      # Set on the other book's reversal that undo_loan_link! runs.
      def as_loan_link
        @loan_link = true
        self
      end

      def guard_loan!(original)
        return if @loan_link || original.kind != "loan"
        event = LoanEvent.where(kind: %w[disbursed repaid]).where(entry_id: original.id)
          .or(LoanEvent.where(kind: %w[disbursed repaid], pocket_entry_id: original.id)).includes(loan: :household).first
        return unless event
        loan = event.loan.lock!
        if event.kind == "disbursed"
          raise Ledger::Error, "This loan came from #{loan.household.name}. Undo it there." if event.pocket_entry_id == original.id
          if loan.paid_cents.positive? || loan.forgiven_cents.positive?
            raise Ledger::Error, "Repayments or forgiveness are recorded on this loan, so the payout can't be undone."
          end
        end
        event
      end

      # The other book's half is reversed as its owner: the borrower for the
      # pocket, the acting member for the household. Whatever goes wrong there,
      # the message is generic: nothing about the pocket leaks.
      def undo_loan_link!(original, event)
        loan = event.loan
        from_household = event.entry_id == original.id
        other_id = from_household ? event.pocket_entry_id : event.entry_id
        if other_id && !Entry.find(other_id).voided?
          book, actor = from_household ? [ loan.pocket, loan.borrower ] : [ loan.household, user ]
          begin
            Ledger::Reverse.new(household: book, user: actor, entry_id: other_id).send(:as_loan_link).call
          rescue Ledger::Error, ActiveRecord::RecordNotFound, ActiveRecord::RecordInvalid
            raise Ledger::Error, "Couldn't undo the loan payment. Nothing changed; try again."
          end
        end

        undo = { household: loan.household, actor: user, amount_cents: event.amount_cents }
        if event.kind == "disbursed"
          loan.update!(status: "cancelled", cancelled_at: Time.current)
          loan.events.create!(kind: "disbursement_undone", **undo)
        else
          loan.events.create!(kind: "repayment_undone", **undo)
          if loan.closed?
            loan.update!(status: "open", closed_at: nil)
            loan.events.create!(kind: "reopened", household: loan.household, actor: user)
          end
        end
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
