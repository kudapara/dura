module Debts
  # Shared plumbing for the services that change a debt: the debt row is
  # locked for the whole transaction, every balance change writes a DebtEvent,
  # and Ledger::Error carries the message people see. None of these touch an
  # envelope or the ledger, except Debts::Pay when asked to record a spend.
  class Base
    attr_reader :debt, :user

    def self.call(...) = new(...).call

    def initialize(debt:, user:)
      @debt, @user = debt, user
    end

    def call
      ApplicationRecord.transaction do
        debt.lock!
        perform
      end
    end

    private
      def perform = raise(NotImplementedError)

      def household = debt.household
      def fmt(cents) = household.format_money(cents)

      def event!(kind, **attrs)
        debt.events.create!(household: household, actor: user, kind: kind, balance_after_cents: debt.balance_cents,
          occurred_on: household.today, **attrs)
      end

      def member!
        return if household.memberships.exists?(user_id: user.id)
        raise Ledger::Error, "Only members of #{household.name} can do that."
      end

      def active!
        raise Ledger::Error, "This debt is #{debt.paid_off? ? "paid off" : "archived"}. Reopen it first." unless debt.active?
      end

      def close_as!(status)
        debt.update!(status: status, closed_at: Time.current)
        event!(status)
      end
  end
end
