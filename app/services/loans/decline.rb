module Loans
  # R34: decline, with an optional note. Nothing moves.
  class Decline < Base
    def initialize(loan:, user:, note: nil)
      super(loan:, user:)
      @note = note
    end

    def call
      super.tap { |loan| Notifications.publish(:loan_answered, subject: loan, household: loan.household, actor: user) }
    end

    private
      def perform
        pending!
        member!
        raise Ledger::Error, "You asked for this loan; cancel it instead." if user.id == loan.requested_by_id
        loan.update!(status: "declined", decided_by: user, decided_at: Time.current, decision_note: @note.presence)
        event!("declined", note: @note.presence)
        loan
      end
  end
end
