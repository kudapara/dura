module DebtsHelper
  def debt_month(date) = date.strftime("%B %Y")

  def debt_months(count) = pluralize(count, "month")

  # The big line: "Debt-free by March 2028", or why there is no date.
  def debt_plan_headline(plan)
    if plan.empty?
      "No debts in the plan yet"
    elsif !plan.payable?
      "None of these get paid off at their minimums"
    elsif plan.capped?
      "Not debt-free within #{Debts::Plan::MAX_MONTHS / 12} years at these payments"
    else
      "Debt-free by #{debt_month(plan.debt_free_on)}"
    end
  end

  # "<N> months sooner and <amount> less interest than minimums only".
  def debt_plan_comparison(plan)
    return if plan.empty? || !plan.payable? || plan.capped?
    if plan.baseline_capped?
      return "Paying the minimums only would take more than #{Debts::Plan::MAX_MONTHS / 12} years."
    end
    sooner, saved = plan.months_sooner, plan.interest_saved_cents
    if sooner.zero? && saved.zero?
      "The same as paying the minimums only. Put something extra in to get there sooner."
    else
      "#{debt_months(sooner)} sooner and #{money(saved)} less interest than minimums only."
    end
  end

  def debt_row_source(row)
    row.item.source == :dura_loan ? "Dura loan" : row.item.record.kind_label
  end

  def debt_row_link(row)
    record = row.item.record
    row.item.source == :dura_loan ? loan_path(record) : debt_path(record)
  end

  def debt_row_rate(row)
    row.item.flat? ? "Flat, fixed when agreed" : row.item.record.rate_label
  end

  # Why a debt has no date, in plain words.
  def debt_stuck_line(row)
    item = row.item
    if item.minimum_cents.zero?
      "No monthly payment is set, so this never gets paid off. Add a minimum payment to put it in the plan."
    else
      "Never paid off at #{money(item.minimum_cents)} a month: the interest is #{money(row.first_interest_cents)} a month. " \
        "Raise the payment above that to put it in the plan."
    end
  end

  # A strategy's outcome in a few words, for the side-by-side cards.
  StrategyCard = Data.define(:strategy, :label, :when_line, :interest_cents, :first_name, :first_on, :blurb)

  STRATEGY_BLURBS = {
    "highest_interest" => "Pays the least interest overall.",
    "smallest_balance" => "Clears whole debts sooner, one at a time."
  }.freeze

  def debt_strategy_cards(overview)
    DebtPlan::STRATEGIES.map do |strategy|
      plan = overview.plan_for(strategy)
      first = plan.rows.select(&:paid_off?).min_by(&:payoff_month)
      when_line = plan.capped? || !plan.payable? ? "No date" : debt_month(plan.debt_free_on)
      StrategyCard.new(strategy: strategy, label: DebtPlan::STRATEGY_LABELS[strategy], when_line: when_line,
        interest_cents: plan.capped? ? nil : plan.interest_cents, first_name: first&.item&.name, first_on: first&.payoff_on,
        blurb: STRATEGY_BLURBS[strategy])
    end
  end

  # The payoff chart: the total still owed at the end of each month, for this
  # plan and for minimums only, as SVG paths in a 0..W x 0..H box. Months run
  # left to right, so a steeper line is a sooner finish. The x axis stops a
  # little past the plan's own finish so its shape stays readable; minimums
  # only runs off the edge when it takes far longer, and the caption says so.
  PayoffChart = Data.define(:line, :area, :baseline, :span, :plan_x, :base_runs_off, :start_cents, :ticks)

  CHART_W = 600
  CHART_H = 180

  def debt_payoff_chart(plan)
    return if plan.empty? || !plan.payable? || plan.capped?
    start = plan.rows.reject(&:stuck?).sum { it.item.balance_cents }
    return unless start.positive?
    totals = ->(timeline) { [ start ] + timeline.map { it.values.sum } }
    ours = totals.(plan.timeline)
    base = totals.(plan.baseline.timeline)
    base_months = plan.baseline_capped? ? Debts::Plan::MAX_MONTHS : plan.baseline_months
    span = [ [ plan.months * 2, 12 ].max, [ base_months, plan.months ].max ].min
    span = [ span, plan.months + 1 ].max
    xy = ->(month, cents) { [ (month * CHART_W.to_f / span).round(1), (CHART_H - cents * CHART_H.to_f / start).round(1) ] }
    path = ->(series) { series.first(span + 1).each_with_index.map { |c, m| x, y = xy.(m, c); "#{m.zero? ? "M" : "L"}#{x} #{y}" }.join(" ") }
    line = path.(ours)
    area = "#{line} L#{xy.(ours.size - 1, 0).first} #{CHART_H} L0 #{CHART_H} Z"
    ticks = [ [ 0, plan.start_on ] ]
    step = span <= 12 ? 3 : span <= 36 ? 6 : 12
    (step...span).step(step) { |m| ticks << [ m, plan.month_on(m + 1) ] }
    PayoffChart.new(line: line, area: area, baseline: path.(base), span: span,
      plan_x: (plan.months * 100.0 / span).round(2), base_runs_off: base_months > span,
      start_cents: start, ticks: ticks.map { |m, d| [ (m * 100.0 / span).round(2), d.strftime("%b %Y") ] })
  end

  def debt_kind_options = Debt::KIND_LABELS.map { |value, label| [ label, value ] }
end
