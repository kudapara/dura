module Loans
  # R1-R3, R33, R36: ask to borrow from the piggy. Nothing moves until another
  # current member approves (Loans::Approve). In a one-member household there
  # is nobody to ask, so the request is approved and paid out at once.
  #
  # Dura never suggests a rate (L-5): rate_bps defaults to 0 and is whatever
  # the member typed.
  class Request < Base
    def initialize(household:, user:, kind:, principal_cents:, months:, rate_bps: 0, purpose: nil,
                   start_on: nil, destination_envelope_id: nil)
      @household, @user = household, user
      @kind, @principal_cents, @months, @rate_bps = kind.to_s, principal_cents, months, rate_bps
      @purpose, @start_on, @destination_envelope_id = purpose, start_on, destination_envelope_id
    end

    def call
      loan = ApplicationRecord.transaction { perform }
      @household.broadcast_table_refresh
      Notifications.publish(:loan_requested, subject: loan, household: @household, actor: @user) if loan.pending?
      loan
    end

    private
      def household = @household

      def perform
        raise Ledger::Error, "Loans come from a shared household's piggy." if household.pocket?
        raise Ledger::Error, "Loans can't be taken from the sample household." if household.demo?
        member!
        raise Ledger::Error, "Pick a personal or a household loan." unless Loan::KINDS.include?(@kind)
        positive_amount!(@principal_cents)
        unless @months.is_a?(Integer) && @months.between?(1, Loan::MAX_MONTHS)
          raise Ledger::Error, "Pick between 1 and #{Loan::MAX_MONTHS} months."
        end
        unless @rate_bps.is_a?(Integer) && @rate_bps.between?(0, Loan::MAX_RATE_BPS)
          raise Ledger::Error, "Interest can be 0% to 100% of the amount, never more."
        end
        destination = destination! if @kind == "joint"
        piggy_covers!(@principal_cents)

        interest = Loan.interest_for(@principal_cents, @rate_bps)
        # N22: the first payment is never before the first month start after
        # today, so a plan never starts before the loan exists.
        earliest = Schedule.earliest_start_on(household)
        first_due = Schedule.due_on_for(household, @start_on.presence || earliest)
        if first_due < earliest
          raise Ledger::Error, "The first payment can be #{I18n.l(earliest, format: "%-d %b %Y")} at the earliest, the first month start after today."
        end

        @loan = household.loans.create!(kind: @kind, requested_by: user, borrower: (user if @kind == "personal"),
          destination_envelope: destination, principal_cents: @principal_cents, rate_bps: @rate_bps,
          interest_cents: interest, total_cents: @principal_cents + interest, months: @months,
          start_on: first_due, purpose: @purpose)
        Schedule.plan(@loan.total_cents, @months, first_due).each.with_index(1) do |(due_on, cents), position|
          @loan.instalments.create!(household: household, position: position, due_on: due_on, amount_cents: cents)
        end
        event!("requested", amount_cents: @principal_cents, details: { rate_bps: @rate_bps, months: @months })

        Approve.new(loan: @loan, user: user).send(:automatically).send(:perform) if household.memberships.count == 1
        @loan
      end

      def loan = @loan

      def destination!
        raise Ledger::Error, "Pick the envelope the cash goes into." if @destination_envelope_id.blank?
        envelope = household.envelopes.find(@destination_envelope_id)
        raise Ledger::Error, "Pick an envelope other than the piggy." if envelope.piggy?
        raise Ledger::Error, "#{envelope.name} is archived." if envelope.archived?
        # R17: a loan is in the piggy's currency, its destination too.
        if (piggy = household.piggy) && envelope.currency_code != piggy.currency_code
          raise Ledger::Error, "A piggy loan is in #{piggy.currency.name}. Pick an envelope that holds #{piggy.currency.name}."
        end
        envelope
      end
  end
end
