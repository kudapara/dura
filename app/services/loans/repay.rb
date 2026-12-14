module Loans
  # R7-R9, N3, AE5, AE9: record a repayment, any amount up to what's left.
  # The agreed total never changes; paying it all early closes the loan.
  #
  #   joint:    household entry "loan": chosen envelope -X, piggy +X. Any
  #             member can record it.
  #   personal: pocket entry "loan" (the borrower's book): pocket envelope -X,
  #             External:loans +X; household entry "loan": External:loans -X,
  #             piggy +X. Only the borrower can record it: it's their pocket.
  #
  # The household sees "Rudo repaid the piggy: Phone, 4 of 12" and the piggy
  # rise; never the pocket's balance or entries (R16, N7).
  class Repay < Base
    def initialize(loan:, user:, amount_cents:, from_envelope_id: nil, note: nil, occurred_at: nil)
      super(loan:, user:)
      @amount_cents, @from_envelope_id, @note, @occurred_at = amount_cents, from_envelope_id, note, occurred_at
    end

    private
      def perform
        open!
        positive_amount!(@amount_cents)
        remaining = loan.remaining_cents
        raise Ledger::Error, "Only #{fmt(remaining)} is left to repay." if @amount_cents > remaining
        progress = loan.schedule.progress_label(loan.paid_cents, @amount_cents)
        piggy = household.piggy
        what = "#{loan.label}, #{progress}"

        if loan.joint?
          member!
          raise Ledger::Error, "Pick the envelope the repayment comes from." if @from_envelope_id.blank?
          raise Ledger::Error, "Pick an envelope other than the piggy." if @from_envelope_id.to_i == piggy.id
          from = household.envelopes.find(@from_envelope_id)
          raise Ledger::Error, repay_currency_message(piggy) if from.currency_code != piggy.currency_code
          entry = Ledger::RecordLoan.call(household: household, user: user, occurred_at: @occurred_at,
            legs: [ [ :envelope, @from_envelope_id, -@amount_cents ], [ :envelope, piggy.id, @amount_cents ] ],
            note: "Repaid the piggy: #{what}")
        else
          borrower = loan.borrower
          if borrower.former_member? || loan.pocket.nil?
            raise Ledger::Error, "#{borrower.display_name} has closed their account. Another member can forgive what's left."
          end
          raise Ledger::Error, "Only #{borrower.display_name} can repay this loan, from their pocket." if user.id != borrower.id
          pocket = loan.pocket
          from = @from_envelope_id.present? ? pocket.envelopes.find(@from_envelope_id) : pocket.envelopes.spendable.ordered.first
          raise Ledger::Error, "Pick the pocket envelope the repayment comes from." if from.nil?
          raise Ledger::Error, repay_currency_message(piggy) if from.currency_code != piggy.currency_code
          pocket_entry = Ledger::RecordLoan.call(household: pocket, user: user, occurred_at: @occurred_at,
            legs: [ [ :envelope, from.id, -@amount_cents ], [ :loans, nil, @amount_cents ] ],
            note: "Repaid the piggy in #{household.name}: #{what}")
          entry = Ledger::RecordLoan.call(household: household, user: user, occurred_at: @occurred_at,
            legs: [ [ :loans, nil, -@amount_cents ], [ :envelope, piggy.id, @amount_cents ] ],
            note: "#{borrower.display_name} repaid the piggy: #{what}")
        end

        event!("repaid", amount_cents: @amount_cents, entry: entry, pocket_entry: pocket_entry,
          note: @note.presence, details: { of: progress })
        close_if_settled!
        entry
      end

      # R17: repayments are in the piggy's currency. Said to the person paying
      # (a member, or the borrower about their own pocket), so it can be plain.
      def repay_currency_message(piggy)
        "Repayments go back to the piggy in #{piggy.currency.name}. Change the money into an envelope of #{piggy.currency.name} first."
      end
  end
end
