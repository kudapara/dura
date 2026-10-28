module LoansHelper
  # Status words for a loan card: "Waiting for approval", "Behind", ...
  def loan_status(loan)
    text, css = case loan.status
    when "pending" then [ "Waiting for approval", "wait" ]
    when "open" then loan.behind? ? [ "Behind", "behind" ] : [ "Open", "open" ]
    when "closed" then [ "Paid off", "closed" ]
    when "declined" then [ "Declined", "off" ]
    when "cancelled" then [ "Cancelled", "off" ]
    end
    tag.span(text, class: "lpill #{css}")
  end

  def loan_kind_line(loan)
    if loan.personal?
      "#{loan.borrower.display_name} borrowed, to their pocket"
    else
      "The household borrowed, into #{loan.destination_envelope&.name || "an envelope"}"
    end
  end

  # L-1 + L-3 (N6): money lent, amount paid to borrower and the flat rate,
  # always together, with the annual equivalent and the warning above 60%.
  def loan_disclosure(loan)
    lines = safe_join(loan.disclosure_lines.map { |k, v| tag.div(tag.span(k) + tag.b(v), class: "kv") })
    return tag.div(lines, class: "disclosure") unless loan.high_annual_rate?
    tag.div(lines, class: "disclosure") + loan_rate_warning(loan.annual_equivalent_bps)
  end

  def loan_rate_warning(annual_bps)
    tag.p(class: "note warn rate-warn", role: "note") do
      "That's about #{Loan.format_rate(annual_bps)} a year, more than most lenders charge. " \
        "You can still go ahead: it's your household's choice."
    end
  end

  # "1 Nov 2026"
  def loan_date(date) = l(date, format: "%-d %b %Y")

  # Start months a request or reschedule can pick: this month's start and the
  # next 12. Labels say when the first instalment is due.
  def loan_start_options(household, selected: nil)
    this_month = household.month_range.begin.to_date
    selected = (selected.presence || Loans::Schedule.default_start_on(household)).to_s
    options = (0..12).map do |i|
      date = this_month.advance(months: i)
      label = "#{loan_date(date)}#{" (this month)" if i.zero?}"
      tag.option(label, value: date.iso8601, selected: date.iso8601 == selected)
    end
    safe_join(options)
  end

  def loan_instalment_line(loan)
    rows = loan.instalments.to_a
    first, last = rows.first&.amount_cents, rows.last&.amount_cents
    if rows.size == 1
      "One payment of #{money(first)}"
    elsif first == last
      "#{rows.size} × #{money(first)} a month"
    else
      "#{rows.size - 1} × #{money(first)}, then #{money(last)}"
    end
  end

  def loan_row_state(row, today)
    if row.settled?
      row.forgiven_cents.positive? && row.paid_cents.zero? ? "Forgiven" : "Paid"
    elsif row.paid_cents.positive?
      "#{money(row.paid_cents)} paid"
    elsif row.due_on < today
      "Behind"
    elsif row.due_on == today
      "Due today"
    else
      "Due"
    end
  end
end
