module Loans
  # Shared plumbing for the services that act on an existing loan: the loan
  # row is locked for the whole transaction, every action writes a LoanEvent
  # (D5), and Ledger::Error carries the message people see.
  class Base
    attr_reader :loan, :user

    def self.call(...) = new(...).call

    def initialize(loan:, user:)
      @loan, @user = loan, user
    end

    def call
      result = ApplicationRecord.transaction do
        loan.lock!
        perform
      end
      household.broadcast_table_refresh
      result
    end

    private
      def perform = raise(NotImplementedError)

      def household = loan.household
      def fmt(cents) = household.format_money(cents)

      def event!(kind, **attrs)
        loan.events.create!(household: household, actor: user, kind: kind, **attrs)
      end

      def member!
        return if household.memberships.exists?(user_id: user.id)
        raise Ledger::Error, "Only members of #{household.name} can do that."
      end

      def open!
        raise Ledger::Error, "This loan isn't open." unless loan.open?
      end

      def pending!
        raise Ledger::Error, "This request has already been #{loan.status}." unless loan.pending?
      end

      def positive_amount!(cents)
        raise Ledger::Error, "Amount must be more than zero." unless cents.is_a?(Integer) && cents.positive?
        cents
      end

      # N5 / AE2 / AE8: never lend more than the piggy's cash. The piggy row is
      # locked so a spend can't slip in between the check and the payout.
      def piggy_covers!(principal_cents, when_approving: false)
        piggy = household.envelopes.lock.find_by!(kind: "piggy")
        return piggy if piggy.balance_cents >= principal_cents
        available = fmt([ piggy.balance_cents, 0 ].max)
        if when_approving
          raise Ledger::Error, "The piggy has #{available} in cash now, not enough for this #{fmt(principal_cents)} loan. Nothing moved."
        else
          raise Ledger::Error, "The piggy has #{available} in cash. You can borrow up to #{available}."
        end
      end

      def close_if_settled!
        loan.reload
        return unless loan.open? && loan.remaining_cents.zero?
        loan.update!(status: "closed", closed_at: Time.current)
        event!("closed")
      end
  end
end
