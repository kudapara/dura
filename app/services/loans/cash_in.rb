module Loans
  # N3 / R6: a cash-in with "Repay piggy" rows. The cash-in is recorded as
  # usual (Ledger::RecordCashIn), each repayment row's cash lands in an
  # envelope of the book being cashed into, and Loans::Repay moves it on to
  # the piggy from there. One transaction: if a repayment is refused, nothing
  # is recorded.
  #
  #   shared household: rows for its open joint loans; the cash lands in the
  #                     envelope the loan went into (or the first envelope
  #                     if that one is gone), then household envelope -> piggy.
  #   private pocket:   rows for the owner's open personal loans paid out into
  #                     this pocket; the cash lands in the pocket's first
  #                     envelope, then pocket -> the household's piggy.
  class CashIn
    Row = Data.define(:loan, :due_cents)

    def self.call(...) = new(...).call

    # The loans whose instalments are due now, for the cash-in form.
    def self.rows(household, user)
      repayable(household, user).filter_map do |loan|
        due = loan.schedule.due_cents
        Row.new(loan: loan, due_cents: due) if due.positive?
      end
    end

    # Loans a cash-in into `household` by `user` can repay.
    def self.repayable(household, user)
      loans = if household.pocket?
        return [] unless household.pocket_owner_id == user.id
        Loan.outstanding.where(kind: "personal", pocket_id: household.id, borrower_id: user.id)
      elsif household.loans?
        household.loans.outstanding.where(kind: "joint")
      else
        Loan.none
      end
      loans.includes(:household, :destination_envelope, :borrower).order(:start_on, :id).to_a
    end

    def initialize(household:, user:, splits:, repayments:, **cash_in)
      @household, @user, @cash_in = household, user, cash_in
      @splits = splits.to_h.transform_keys(&:to_s)
      @repayments = repayments.to_h.transform_keys(&:to_s).reject { |_, cents| cents.to_i.zero? }
    end

    def call
      return record_cash_in(@splits) if @repayments.empty?

      ApplicationRecord.transaction do
        loans = self.class.repayable(@household, @user).index_by { it.id.to_s }
        plan = @repayments.map do |loan_id, cents|
          loan = loans[loan_id] or raise(Ledger::Error, "That loan can't be repaid from here.")
          raise Ledger::Error, "Repayments can't be negative." unless cents.is_a?(Integer) && cents.positive?
          [ loan, cents, landing_envelope(loan) ]
        end

        splits = @splits.dup
        plan.each { |_, cents, envelope| splits[envelope.id.to_s] = splits[envelope.id.to_s].to_i + cents }
        entry = record_cash_in(splits)
        plan.each do |loan, cents, envelope|
          Loans::Repay.call(loan: loan, user: @user, amount_cents: cents, from_envelope_id: envelope.id,
            occurred_at: entry.occurred_at)
        end
        entry
      end
    end

    private
      def record_cash_in(splits)
        Ledger::RecordCashIn.call(household: @household, user: @user, splits: splits, **@cash_in)
      end

      def landing_envelope(loan)
        dest = loan.destination_envelope if loan.joint?
        envelope = dest if dest && !dest.archived? && dest.household_id == @household.id
        envelope ||= @household.envelopes.spendable.ordered.first
        envelope or raise(Ledger::Error, "Add an envelope first: the repayment passes through one on its way to the piggy.")
      end
  end
end
