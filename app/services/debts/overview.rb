module Debts
  # Read model for "Paying off debt": the household's outside debts plus the
  # Dura loans that the household or this person owes, fed to Debts::Plan
  # with the household's remembered strategy and extra.
  #
  # Which Dura loans: the household's open joint loans (the household owes
  # them) and the viewer's own open personal loans. Another member's personal
  # loan is theirs to pay, so it stays on the Loans screen and out of this
  # plan. Loans exist only in real shared households (Household#loans?), so a
  # private pocket or the sample household plans outside debts alone. Nothing
  # here reads a private pocket.
  #
  # Mukando pool loans are left out on purpose: each is one payment on a due
  # date in a group's own book, not a monthly debt of this household.
  class Overview
    attr_reader :household, :viewer, :preferences

    def initialize(household, viewer:, strategy: nil, extra_cents: nil)
      @household = household
      @viewer = viewer
      @preferences = DebtPlan.for(household)
      @strategy = strategy.presence || preferences.strategy
      @extra_cents = extra_cents || preferences.extra_cents
    end

    def strategy = @strategy
    def extra_cents = @extra_cents

    def debts = @debts ||= household.debts.active.ordered.to_a

    def closed_debts = @closed_debts ||= household.debts.where.not(status: "active").order(closed_at: :desc, id: :desc).to_a

    def loans
      @loans ||= if household.loans?
        household.loans.outstanding.includes(:instalments, :borrower, :household)
          .where("loans.kind = 'joint' OR loans.borrower_id = ?", viewer.id).order(:created_at, :id).to_a
      else
        []
      end
    end

    def items = @items ||= debts.map(&:plan_item) + loans.map { loan_item(it) }

    def plan = plan_for(strategy)

    # The same debts and extra under either strategy, for the side-by-side
    # comparison on the page.
    def plan_for(strategy)
      @plans ||= {}
      @plans[strategy.to_s] ||= Plan.new(items, strategy: strategy, extra_cents: extra_cents, start_on: household.today.next_month)
    end

    # The figure people owe in all, outside and Dura.
    def total_owed_cents = items.sum(&:balance_cents)

    # A sensible top for the slider: twice the minimums, at least 500 units,
    # and always enough to show the saved extra.
    def slider_max_cents
      base = [ plan.minimums_cents * 2, 50_000 ].max
      top = [ base, extra_cents ].max
      (top + 999) / 1_000 * 1_000
    end

    private
      def loan_item(loan)
        schedule = loan.schedule.rows.reject(&:settled?).map(&:outstanding_cents)
        Plan::Item.new(key: "loan-#{loan.id}", name: loan.label, balance_cents: loan.remaining_cents, annual_rate_bps: 0,
          minimum_cents: schedule.first.to_i, schedule: schedule, source: :dura_loan, record: loan)
      end
  end
end
