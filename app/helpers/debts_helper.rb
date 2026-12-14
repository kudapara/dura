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

  def debt_kind_options = Debt::KIND_LABELS.map { |value, label| [ label, value ] }
end
