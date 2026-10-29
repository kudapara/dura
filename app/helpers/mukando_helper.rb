# Mukando screens (M13, M14). Words people see about the group's book.
module MukandoHelper
  TERMS_SECTION_4 = "section-4-money-records-only".freeze

  # T-2 (Legal rulings 5.5), word for word, on every mukando screen, with
  # "Terms" linked to the Terms of Use section 4.
  def mukando_footer
    tag.footer(class: "mk-footer", id: "mukando-footer") do
      safe_join([ "Dura only keeps your group's records. Your money stays with your members: Dura never holds or moves it. ",
        link_to("Terms", terms_path(anchor: TERMS_SECTION_4)) ])
    end
  end

  def mukando_back(group = nil)
    group&.persisted? ? back_link(group.name, mukando_group_path(group)) : back_link("Mukando", mukando_root_path)
  end

  def mukando_date(date) = l(date, format: "%-d %b %Y")

  # Month 2 (5 Dec 2026).
  def mukando_month(cycle, index)
    "Month #{index + 1} (#{mukando_date(cycle.due_on(index))})"
  end

  # R23: confirmed and waiting are never shown as the same thing.
  def mukando_status(entry)
    text, css = case entry.status
    when "confirmed" then [ "Confirmed", "ok" ]
    when "disputed" then [ "Disputed", "bad" ]
    when "reversed" then [ "Reversed", "off" ]
    else [ "Waiting for confirmation", "wait" ]
    end
    tag.span(text, class: "mk-pill #{css}")
  end

  # Where the money went: "into Rudo — EcoCash", "from Chipo's cash".
  def mukando_where(entry)
    if entry.from_location && entry.to_location then "#{entry.from_location.label} → #{entry.to_location.label}"
    elsif entry.to_location then "into #{entry.to_location.label}"
    elsif entry.from_location then "from #{entry.from_location.label}"
    end
  end

  # Who still has to answer an entry, by first name.
  def mukando_waiting_on(entry)
    names = entry.confirmations.select(&:pending?).map { it.member.display_name }
    names.any? ? "Waiting for #{names.to_sentence}" : nil
  end

  def mukando_location_options(locations, selected)
    options_for_select(locations.map { [ it.name, it.id ] }, selected)
  end

  # L-1 (R45): money lent, amount paid to the borrower and the flat rate,
  # always together; then Legal's P2 warning above 5.00% a year (C-1).
  def mukando_loan_disclosure(loan)
    lines = safe_join(loan.disclosure_lines.map { |k, v| tag.div(tag.span(k) + tag.b(v), class: "kv") })
    rows = tag.div(lines, class: "disclosure")
    loan.high_annual_rate? ? rows + mukando_loan_warning(loan) : rows
  end

  # Rulings 5.7, P2 loan warning, word for word.
  def mukando_loan_warning(loan)
    g = loan.group
    tag.p(class: "note warn rate-warn mk-loan-warn", role: "note") do
      "That's about #{::Loan.format_rate(loan.annual_equivalent_bps)} a year: #{g.format_money(loan.charge_cents)} on " \
        "#{g.format_money(loan.principal_cents)}, repaid by #{mukando_date(loan.due_on)}. Zimbabwe's law limits interest on any loan, " \
        "including in a savings group, to 5% a year at present. Interest above that can't be enforced, and the borrower can " \
        "claim back what was paid above it for two years. The charge is your group's own rule. Dura doesn't set or advise on rates."
    end
  end

  # C-11: factual words only (what was lent, what is left, the date).
  def mukando_loan_state(loan)
    text, css = case loan.state
    when "pending" then [ "Waiting for #{loan.borrower_member.display_name} to confirm", "wait" ]
    when "open" then [ "Open", "wait" ]
    when "repaid" then [ "Repaid", "ok" ]
    else [ "Reversed", "off" ]
    end
    tag.span(text, class: "mk-pill #{css}")
  end

  # The kind of date each Record form asks for (M20 #6).
  def mukando_when_label(kind)
    case kind
    when "contribution" then "When was it paid?"
    when "payout" then "When was the pot paid out?"
    when "loan" then "When was the money lent?"
    when "repayment" then "When was it repaid?"
    when "handover" then "When was it handed over?"
    else "When?"
    end
  end

  # Confirmed / waiting / disputed amounts, never folded together (M20 #2).
  def mukando_change_lines(waiting_cents, disputed_cents)
    parts = []
    parts << "#{waiting_cents.positive? ? "+" : "−"}#{gmoney(waiting_cents.abs)} waiting" if waiting_cents.nonzero?
    parts << "#{disputed_cents.positive? ? "+" : "−"}#{gmoney(disputed_cents.abs)} disputed" if disputed_cents.nonzero?
    safe_join(parts.map { tag.small(it, class: "role #{"bad-text" if it.include?("disputed")}") })
  end
end
