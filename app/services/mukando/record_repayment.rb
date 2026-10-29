module Mukando
  # R26 / L-4: a part or full repayment of a pool loan, landing in a named
  # location, any time before the share-out. Nothing is ever added for paying
  # late. The borrower confirms.
  class RecordRepayment < Base
    attr_reader :group, :user

    def initialize(group:, user:, loan_id:, amount_cents:, location_id:, occurred_on: nil, note: nil)
      @group, @user = group, user
      @loan_id, @amount_cents, @location_id = loan_id, amount_cents, location_id
      @occurred_on, @note = occurred_on, note
    end

    private
      def perform
        keeper!
        cycle = open_cycle!
        loan = cycle.loans.find_by(id: @loan_id) or raise Error, "That loan isn't in this cycle."
        raise Error, "That loan isn't open." unless loan.open?
        borrower = active_member!(loan.borrower_member_id, settling: true)
        amount = amount!(@amount_cents)
        if amount > loan.unrecorded_cents
          raise Error, "#{borrower.display_name} has #{fmt([ loan.unrecorded_cents, 0 ].max)} left to repay."
        end
        record!(involved: [ borrower ], kind: "loan_repayment", cycle: cycle, member: borrower, loan: loan,
          amount_cents: amount, to_location: location!(@location_id), occurred_on: date!(@occurred_on), note: @note)
      end
  end
end
