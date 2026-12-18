module EntriesHelper
  # note is the entry's own memo when it is not already part of the title or
  # sub-line (a spend's note is its title, a loan's too); the row renders it on
  # its own line, clamped until the row is expanded.
  EntryRow = Data.define(:icon, :title, :sub, :amount, :tone, :note)

  # Port of the prototype txLi: icon, title, subtitle, signed amount.
  def entry_row(entry, household:, envelopes:, context: nil)
    # Every amount in the currency it moved in (R5); the home currency reads
    # exactly as it always has.
    fmt = ->(c, code = nil) { household.format_money(c, code) }
    name = ->(id) { envelopes[id.to_i]&.name || "?" }
    date = l(entry.occurred_at.in_time_zone(household.zone).to_date, format: :short)
    source = entry.reversal? ? entry.reversed_entry : entry

    row = case source.kind
    when "cash_in"
      ci = source.cash_in
      part = context ? source.amount_for(context) : ci.cash_cents
      cost = ci.exchange_cost_cents
      cost_text = if ci.cross_currency? then ", from #{fmt.(ci.electronic_cents, ci.electronic_currency_code)}"
      elsif cost.positive? then ", exchange cost #{fmt.(cost, ci.currency_code)}"
      end
      EntryRow.new("ph:bank", "Cashed in from #{ci.funding_source.name}", "#{date}#{cost_text}", "+#{fmt.(part, ci.currency_code)}", "pos", source.note)
    when "spend"
      sp = source.spend
      budget = envelopes[sp.budget_envelope_id]
      sub = "#{date}, #{budget&.name}#{sp.borrowed? ? " paid with #{name.(sp.cash_envelope_id)} cash" : ""}"
      code = envelopes[sp.cash_envelope_id]&.currency_code
      EntryRow.new(budget ? "env:#{budget.color}" : "ph:receipt", source.note.presence || budget&.name || "Spent", sub, "#{Money::MINUS}#{fmt.(sp.amount_cents, code)}", "neg", nil)
    when "adjustment"
      posting = source.envelope_postings.first
      amount = posting&.amount_cents.to_i
      EntryRow.new("ph:calculator", "Count adjustment: #{name.(posting&.account_id)}", "#{date}, #{source.note.to_s.delete_prefix("Cash count: ")}",
        "#{amount.positive? ? "+" : Money::MINUS}#{fmt.(amount.abs, posting&.currency_code)}", amount.positive? ? "pos" : "neg", nil)
    when "loan"
      # Piggy loans (tmp/BRIEF-ledger.md): the note says what it was ("Tendai
      # repaid the piggy: Phone, 4 of 12"); a personal loan's other side is
      # External:loans, so only this book's envelope legs are shown.
      amount = source.envelope_postings.map(&:amount_cents).max_by(&:abs).to_i.abs
      code = source.envelope_postings.first&.currency_code
      signed = context ? source.amount_for(context) : nil
      text = signed ? "#{signed.negative? ? Money::MINUS : "+"}#{fmt.(signed.abs, code)}" : fmt.(amount, code)
      EntryRow.new("ph:piggy-bank", source.note.presence || "Piggy loan", "#{date}, piggy loan", text,
        signed.nil? ? "" : signed.negative? ? "neg" : "pos", nil)
    when "write_off"
      # A memo entry: no cash moved, so the amount carries no sign and an undo
      # leaves it alone.
      w = source.write_off
      EntryRow.new("ph:handshake", "#{name.(w&.debtor_envelope_id)} forgiven",
        "#{date}, debt to #{name.(w&.creditor_envelope_id)} let go", fmt.(w&.amount_cents.to_i, envelopes[w&.creditor_envelope_id]&.currency_code), "", source.note)
    when "investment"
      # What left the envelope, with the costs apart: "$500.00 toward it,
      # $25.55 costs". The investment's name is the title.
      pay = source.investment_payment
      code = pay.currency_code
      parts = []
      parts << "#{fmt.(pay.principal_cents, code)} toward it" if pay.principal_cents.positive?
      parts << "#{fmt.(pay.charges_cents, code)} costs" if pay.charges_cents.positive?
      EntryRow.new("ph:key", "Paid into #{pay.investment.name}", "#{date}, from #{name.(pay.envelope_id)}, #{parts.join(", ")}",
        "#{Money::MINUS}#{fmt.(pay.total_cents, code)}", "neg", source.note)
    when "exchange"
      # Two currencies: the row says both amounts and the rate (AE3); in an
      # envelope's history the amount is that envelope's side.
      x = source.exchange
      rate = x.rate
      sub = "#{date}, #{name.(x.from_envelope_id)} to #{name.(x.to_envelope_id)}, #{rate.describe}"
      sub += ", fee #{fmt.(x.fee_cents, x.from_currency_code)}" if x.fee_cents.positive?
      text, tone = fmt.(x.to_cents, x.to_currency_code), ""
      if context&.id == x.from_envelope_id
        text, tone = "#{Money::MINUS}#{fmt.(x.from_cents + x.fee_cents, x.from_currency_code)}", "neg"
      elsif context&.id == x.to_envelope_id
        text, tone = "+#{text}", "pos"
      end
      EntryRow.new("ph:arrows-clockwise", x.summary(household), sub, text, tone, source.note)
    else
      from = source.envelope_postings.find { |p| p.amount_cents.negative? }
      to = source.envelope_postings.find { |p| p.amount_cents.positive? }
      to_env = envelopes[to&.account_id.to_i]
      icon = source.kind == "settle" ? "ph:handshake" : to_env&.piggy? ? "ph:piggy-bank" : "ph:arrows-left-right"
      amount = to&.amount_cents.to_i
      text, tone = fmt.(amount, to&.currency_code), ""
      if context
        if from&.account_id.to_i == context.id then text, tone = "#{Money::MINUS}#{text}", "neg" else text, tone = "+#{text}", "pos" end
      end
      EntryRow.new(icon, "#{name.(from&.account_id)} to #{name.(to&.account_id)}", "#{date}, #{source.kind == "settle" ? "squared up" : "moved cash"}", text, tone, source.note)
    end

    return row unless entry.reversal?
    undo = row.amount
    undo = undo.start_with?(Money::MINUS) ? undo.delete_prefix(Money::MINUS) : "#{Money::MINUS}#{undo.delete_prefix("+")}" if undo.start_with?(Money::MINUS, "+")
    EntryRow.new("ph:arrow-counter-clockwise", "Undo: #{row.title}", "#{date}, undone", undo, "", row.note)
  end

  # One short name for an entry outside the ledger list (a bill's payments):
  # the member's own note, else what it was for, else its kind. Never blank.
  def entry_label(entry)
    entry.note.presence || entry.spend&.budget_envelope&.name || entry.kind.humanize
  end
end
