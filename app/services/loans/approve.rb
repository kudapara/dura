module Loans
  # R33-R35 / AE8: another current member approves a pending request. The
  # piggy's cash is checked again now; if it no longer covers the loan the
  # approval is refused and nothing moves. Approving pays the loan out
  # (Loans::Disburse) in the same transaction.
  class Approve < Base
    def initialize(loan:, user:, note: nil)
      super(loan:, user:)
      @note = note
    end

    def call
      super.tap { |loan| Notifications.publish(:loan_answered, subject: loan, household: loan.household, actor: user) }
    end

    private
      # One-member household (R36): no approver to wait for.
      def automatically
        @auto = true
        self
      end

      def perform
        pending!
        unless @auto
          member!
          raise Ledger::Error, "You asked for this loan, so another member approves it." if user.id == loan.requested_by_id
        end
        piggy_covers!(loan.principal_cents, when_approving: true)

        loan.update!(decided_by: user, decided_at: Time.current, decision_note: @note.presence)
        event!("approved", note: @note.presence, details: @auto ? { auto: true } : {})
        Disburse.new(loan: loan, user: user).send(:perform)
        loan
      end
  end
end
