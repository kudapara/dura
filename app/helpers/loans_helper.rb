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

  # The verb follows the status, so a request never reads as money already out.
  def loan_kind_line(loan)
    verb = case loan.status
    when "pending" then "wants to borrow"
    when "declined", "cancelled" then "asked to borrow"
    else "borrowed"
    end
    if loan.personal?
      "#{loan.borrower.display_name} #{verb}, to their pocket"
    else
      "The household #{verb}, into #{loan.destination_envelope&.name || "an envelope"}"
    end
  end

  # L-1 + L-3 (N6): money lent, amount paid to borrower and the flat rate,
  # always together, with the annual equivalent and, on a personal loan, the
  # legal rate warning above 5% a year (Legal P1-1..P1-3).
  def loan_disclosure(loan)
    lines = safe_join(loan.disclosure_lines.map { |k, v| tag.div(tag.span(k) + tag.b(v), class: "kv") })
    return tag.div(lines, class: "disclosure") unless loan.high_annual_rate?
    tag.div(lines, class: "disclosure") + loan_rate_warning(loan.annual_equivalent_bps)
  end

  def loan_rate_warning(annual_bps)
    tag.p(class: "note warn rate-warn", role: "note") do
      "That's about #{Loan.format_rate(annual_bps)} a year. Zimbabwe's law limits interest on any loan, " \
        "even between family, to 5% a year at present. Interest above that can't be enforced, and the " \
        "borrower can claim back what was paid above it for two years. You can still go ahead: the rate " \
        "is your household's own agreement. Dura doesn't set or advise on rates."
    end
  end

  # "1 Nov 2026"
  def loan_date(date) = l(date, format: "%-d %b %Y")

  # The date tile on a loan card and the loan page: a behind loan says since
  # when ("Behind since 1 Oct 2026"), not a "Next due" date already past.
  def loan_due_tile(loan)
    label, date = if (since = loan.behind_since)
      [ "Behind since", since ]
    else
      [ "Next due", loan.next_due&.due_on ]
    end
    tag.div(tag.span(label) + tag.b(date ? loan_date(date) : "–"), class: ("behind" if since))
  end

  # Start months a request or reschedule can pick, 13 of them from `from`
  # (a request: the first month start after today, N22; a reschedule: this
  # month's start). Labels say when the first instalment is due.
  def loan_start_options(household, selected: nil, from: household.month_range.begin.to_date)
    this_month = household.month_range.begin.to_date
    selected = (selected.presence || Loans::Schedule.default_start_on(household)).to_s
    options = (0..12).map do |i|
      date = from.advance(months: i)
      label = "#{loan_date(date)}#{" (this month)" if date == this_month}"
      tag.option(label, value: date.iso8601, selected: date.iso8601 == selected)
    end
    safe_join(options)
  end

  # "4 payments of $187.50", or "11 × $183.33, then $183.37" when the last differs.
  def loan_instalment_line(loan)
    rows = loan.instalments.to_a
    first, last = rows.first&.amount_cents, rows.last&.amount_cents
    if rows.size == 1
      "One payment of #{money(first)}"
    elsif first == last
      "#{rows.size} payments of #{money(first)}"
    else
      "#{rows.size - 1} × #{money(first)}, then #{money(last)}"
    end
  end

  # Plan rows: "Paid" (or "Forgiven"), "Behind" (past due, not settled),
  # "Next" (the first unsettled one not yet past due) and "Upcoming" (later).
  # A part-paid row says how much is in.
  def loan_row_states(loan, today = loan.household.today)
    next_seen = false
    loan.schedule.rows.map do |row|
      state = if row.settled?
        row.forgiven_cents.positive? && row.paid_cents.zero? ? "Forgiven" : "Paid"
      elsif row.due_on < today
        "Behind"
      elsif !next_seen && loan.open?
        next_seen = true
        "Next"
      else
        "Upcoming"
      end
      part = !row.settled? && row.paid_cents.positive? ? " · #{money(row.paid_cents)} paid" : ""
      [ row, state, part ]
    end
  end
end
