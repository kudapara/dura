# Mukando screens (M13, M14). Words people see about the group's book.
module MukandoHelper
  TERMS_SECTION_4 = "section-4-money-records-only".freeze

  # T-2 (Legal rulings 5.5), word for word, on every mukando screen, with
  # "Terms" linked to the Terms of Use section 4.
  def mukando_footer
    tag.footer(class: "mk-footer", id: "mukando-footer") do
      safe_join([ "#{Mukando::RECORDS_ONLY} ",
        link_to("Terms", terms_path(anchor: TERMS_SECTION_4)) ])
    end
  end

  def mukando_back(group = nil)
    group&.persisted? ? back_link(group.name, mukando_group_path(group)) : back_link("Mukando", mukando_root_path)
  end

  def mukando_date(date) = Mukando.format_date(date)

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

  # M21: who agreed to a write-off (the keeper's own agreement is implicit).
  def mukando_agreed_by(entry)
    entry.confirmations.select(&:confirmed?).sort_by { [ it.decided_at, it.id ] }.map { it.member.display_name }.to_sentence
  end

  # M21 #4: what she'd pay, debt by debt: "a loan repayment" or "a late round
  # payment to Chipo for month 2". debts: Mukando::ShareOut::Debt list.
  def mukando_debt_words(debts)
    loans, rounds = debts.partition(&:pool?)
    words = loans.any? ? [ "a loan repayment" ] : []
    rounds.group_by(&:creditor).each do |creditor, list|
      months = list.map { it.month_index + 1 }.sort
      words << "a late round payment to #{creditor&.display_name || "the recipient"} for #{"month".pluralize(months.size)} #{months.to_sentence}"
    end
    words.to_sentence(two_words_connector: " or ", last_word_connector: " or ")
  end

  def mukando_location_options(locations, selected)
    options_for_select(locations.map { [ it.name, it.id ] }, selected)
  end

  # L-1 (R45): money lent, amount paid to the borrower and the flat rate,
  # always together; then Legal's P2 warning above 5.00% a year (C-1).
  # charge: true puts "Charge (the group's rule)" directly under the trio and
  # lent_on: true adds "Lent on <date>" (M21 #6: loan check and loan page).
  def mukando_loan_disclosure(loan, charge: false, lent_on: false)
    pairs = loan.disclosure_lines
    pairs += [ [ "Charge (the group's rule)", loan.group.format_money(loan.charge_cents) ] ] if charge
    pairs += [ [ "Lent on", mukando_date(loan.lent_on) ] ] if lent_on
    lines = safe_join(pairs.map { |k, v| tag.div(tag.span(k) + tag.b(v), class: "kv") })
    rows = tag.div(lines, class: "disclosure")
    loan.high_annual_rate? ? rows + mukando_loan_warning(loan) : rows
  end

  # Rulings 5.7, P2 loan warning, word for word.
  def mukando_loan_warning(loan)
    tag.p(loan.rate_warning, class: "note warn rate-warn mk-loan-warn", role: "note")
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
