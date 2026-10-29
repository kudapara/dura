module Loans
  # Schedule math (N4) and the derived state of a loan's instalments.
  #
  #   total      = principal + round(principal x rate)          (flat, fixed)
  #   instalment = floor(total / months) to the cent; the LAST one absorbs the
  #                remainder (AE1: $2,200 / 12 = 11 x $183.33 + $183.37)
  #   due dates  = monthly from the start month, on the household's
  #                month-start day
  #
  # Paid is the sum of live repayments, allocated oldest instalment first.
  # Forgiven is allocated newest first (it shortens the tail, not this month).
  class Schedule
    Row = Data.define(:position, :due_on, :amount_cents, :paid_cents, :forgiven_cents) do
      def outstanding_cents = amount_cents - paid_cents - forgiven_cents
      def settled? = outstanding_cents.zero?
    end

    # [[due_on, amount_cents], ...] for a fresh plan.
    def self.plan(total_cents, months, first_due_on)
      amounts(total_cents, months).each_with_index.map { |cents, i| [ first_due_on.advance(months: i), cents ] }
    end

    # [base, base, ..., last]: floor(total / months), the last takes the rest.
    def self.amounts(total_cents, months)
      base = total_cents / months
      Array.new(months) { |i| i == months - 1 ? total_cents - base * (months - 1) : base }
    end

    # N22: the earliest first payment is the first month start AFTER today.
    def self.earliest_start_on(household) = default_start_on(household)

    # The first due date: the month-start day of the month holding `date`
    # (a household month starting on the 25th that holds the 3rd belongs to
    # the previous calendar month's 25th, so the next one is used).
    def self.due_on_for(household, date)
      date = date.to_date
      candidate = date.change(day: household.month_start_day)
      candidate < date ? candidate.next_month : candidate
    end

    # The next month start strictly after today: the default start month.
    def self.default_start_on(household)
      due_on_for(household, household.today + 1)
    end

    attr_reader :loan

    def initialize(loan)
      @loan = loan
    end

    def paid_cents = @paid_cents ||= loan.events.repayments.sum(:amount_cents).to_i
    def forgiven_cents = @forgiven_cents ||= loan.events.forgiveness.sum(:amount_cents).to_i
    def remaining_cents = loan.total_cents - paid_cents - forgiven_cents

    def rows
      @rows ||= begin
        instalments = loan.instalments.to_a
        paid_left = paid_cents
        paid = instalments.map do |i|
          take = [ paid_left, i.amount_cents ].min
          paid_left -= take
          take
        end
        forgiven_left = forgiven_cents
        forgiven = Array.new(instalments.size, 0)
        instalments.each_index.reverse_each do |idx|
          take = [ forgiven_left, instalments[idx].amount_cents - paid[idx] ].min
          forgiven[idx] = take
          forgiven_left -= take
        end
        instalments.each_with_index.map do |i, idx|
          Row.new(position: i.position, due_on: i.due_on, amount_cents: i.amount_cents,
            paid_cents: paid[idx], forgiven_cents: forgiven[idx])
        end
      end
    end

    def count = rows.size
    def next_due = rows.find { !it.settled? }

    # Behind = an instalment due before today is not settled (N4).
    def behind?(today = loan.household.today)
      loan.open? && rows.any? { !it.settled? && it.due_on < today }
    end

    # The due date of the oldest instalment that is past due and not settled
    # ("Behind since 1 Oct 2026"), or nil when the loan isn't behind.
    def behind_since(today = loan.household.today)
      return unless loan.open?
      rows.find { !it.settled? && it.due_on < today }&.due_on
    end

    def due_cents(today = loan.household.today)
      rows.select { it.due_on <= today }.sum(&:outstanding_cents)
    end

    # "4 of 12": the last instalment a repayment of `amount_cents` reaches,
    # given what was paid before it.
    def progress_label(paid_before_cents, amount_cents)
      reached = paid_before_cents + amount_cents
      position = rows.find { |r| (reached -= r.amount_cents) <= 0 }&.position || count
      "#{position} of #{count}"
    end
  end
end
