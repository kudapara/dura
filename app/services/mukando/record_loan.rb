module Mukando
  # F4 / R26 / R40 / M7 / L-6: the keeper records a loan from the savings
  # pool to a member of the cycle, leaving a named location. The charge comes
  # from the cycle's rules (never suggested, L-5) and is capped at the
  # principal (L-2). Due in full on the cycle's last day. The borrower
  # confirms; until she does, the loan is pending but already holds its share
  # of the lendable money, so it can't be lent twice.
  class RecordLoan < Base
    attr_reader :group, :user

    def initialize(group:, user:, member_id:, principal_cents:, location_id:, occurred_on: nil, note: nil)
      @group, @user = group, user
      @member_id, @principal_cents, @location_id = member_id, principal_cents, location_id
      @occurred_on, @note = occurred_on, note
    end

    private
      def perform
        keeper!
        cycle = open_cycle!
        raise Error, "This cycle has no savings pool, so there are no loans." unless cycle.lending?
        borrower = participant!(cycle, @member_id)
        principal = amount!(@principal_cents)
        lent_on = date!(@occurred_on)
        raise Error, "Loans are repaid by #{Mukando.format_date(cycle.ends_on)}, so none can start after it." if lent_on >= cycle.ends_on
        lendable = group.book.cycle(cycle).lendable_cents
        raise Error, "The pool can lend #{fmt([ lendable, 0 ].max)} (savings and repayments only)." if principal > lendable
        location = location!(@location_id)
        covers!(location, principal)

        charge = Loan.charge_for(principal, cycle.loan_charge_bps)
        loan = group.loans.create!(cycle: cycle, borrower_member: borrower, principal_cents: principal,
          charge_bps: cycle.loan_charge_bps, charge_cents: charge, total_cents: principal + charge,
          lent_on: lent_on, due_on: cycle.ends_on)
        record!(involved: [ borrower ], kind: "loan_out", cycle: cycle, member: borrower, loan: loan,
          amount_cents: principal, from_location: location, occurred_on: lent_on, note: @note)
        loan
      end
  end
end
