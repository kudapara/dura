module Loans
  # Pays an approved loan out of the piggy (N1, tmp/BRIEF-ledger.md). Only
  # called from Loans::Approve, inside its transaction.
  #
  #   joint:    household entry "loan": piggy -P, chosen envelope +P.
  #   personal: household entry "loan": piggy -P, External:loans +P;
  #             pocket entry "loan" (written as the borrower):
  #             External:loans -P, first pocket envelope +P.
  #
  # Like Ledger::PayAllowance, a refusal on the pocket side says nothing about
  # the pocket to anyone but its owner, and rolls the whole approval back.
  class Disburse < Base
    private
      def perform
        piggy = household.piggy
        principal = loan.principal_cents
        if loan.joint?
          entry = Ledger::RecordLoan.call(household: household, user: user,
            legs: [ [ :envelope, piggy.id, -principal ], [ :envelope, loan.destination_envelope_id, principal ] ],
            note: "Loan from the piggy: #{loan.label}")
        else
          borrower = loan.borrower
          entry = Ledger::RecordLoan.call(household: household, user: user,
            legs: [ [ :envelope, piggy.id, -principal ], [ :loans, nil, principal ] ],
            note: "Loan from the piggy to #{borrower.display_name}: #{loan.label}")
          pocket = Users::Pocket.find_or_create_for(borrower, like: household)
          unless pocket.currency_code == household.currency_code && pocket.currency_symbol == household.currency_symbol
            raise Ledger::Error, refusal(borrower)
          end
          # R17: paid out in the piggy's currency, into a pocket envelope of it.
          envelope = pocket.envelopes.spendable.ordered.find_by(currency_code: piggy.currency_code) ||
            (pocket.piggy if pocket.piggy&.currency_code == piggy.currency_code) or raise(Ledger::Error, refusal(borrower))
          pocket_entry = Ledger::RecordLoan.call(household: pocket, user: borrower,
            legs: [ [ :loans, nil, -principal ], [ :envelope, envelope.id, principal ] ],
            note: "Loan from the piggy in #{household.name}: #{loan.label}")
        end
        loan.update!(status: "open", disbursed_at: Time.current, pocket: pocket)
        event!("disbursed", amount_cents: principal, entry: entry, pocket_entry: pocket_entry)
        entry
      end

      def refusal(borrower)
        if borrower == user
          "Your private pocket uses a different currency from #{household.name}, so it can't take this loan."
        else
          "#{borrower.display_name}'s loan can't be paid out from #{household.name}."
        end
      end
  end
end
