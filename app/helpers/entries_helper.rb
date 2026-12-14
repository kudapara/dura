module EntriesHelper
  # note is the entry's own memo when it is not already part of the title or
  # sub-line (a spend's note is its title, a loan's too); the row renders it on
  # its own line, clamped until the row is expanded.
  EntryRow = Data.define(:icon, :title, :sub, :amount, :tone, :note)

  # Port of the prototype txLi: icon, title, subtitle, signed amount.
  def entry_row(entry, household:, envelopes:, context: nil)
    fmt = ->(c) { household.format_money(c) }
    name = ->(id) { envelopes[id.to_i]&.name || "?" }
    date = l(entry.occurred_at.in_time_zone(household.zone).to_date, format: :short)
    source = entry.reversal? ? entry.reversed_entry : entry

    row = case source.kind
    when "cash_in"
      ci = source.cash_in
      part = context ? source.amount_for(context) : ci.cash_cents
      cost = ci.exchange_cost_cents
      EntryRow.new("ph:bank", "Cashed in from #{ci.funding_source.name}", "#{date}#{cost.positive? ? ", exchange cost #{fmt.(cost)}" : ""}", "+#{fmt.(part)}", "pos", source.note)
    when "spend"
      sp = source.spend
      budget = envelopes[sp.budget_envelope_id]
      sub = "#{date}, #{budget&.name}#{sp.borrowed? ? " paid with #{name.(sp.cash_envelope_id)} cash" : ""}"
      EntryRow.new(budget&.emoji.presence || "ph:receipt", source.note.presence || budget&.name || "Spent", sub, "-#{fmt.(sp.amount_cents)}", "neg", nil)
    when "adjustment"
      posting = source.envelope_postings.first
      amount = posting&.amount_cents.to_i
      EntryRow.new("ph:calculator", "Count adjustment: #{name.(posting&.account_id)}", "#{date}, #{source.note.to_s.delete_prefix("Cash count: ")}",
        "#{amount.positive? ? "+" : "-"}#{fmt.(amount.abs)}", amount.positive? ? "pos" : "neg", nil)
    when "loan"
      # Piggy loans (tmp/BRIEF-ledger.md): the note says what it was ("Tendai
      # repaid the piggy: Phone, 4 of 12"); a personal loan's other side is
      # External:loans, so only this book's envelope legs are shown.
      amount = source.envelope_postings.map(&:amount_cents).max_by(&:abs).to_i.abs
      signed = context ? source.amount_for(context) : nil
      text = signed ? "#{signed.negative? ? "-" : "+"}#{fmt.(signed.abs)}" : fmt.(amount)
      EntryRow.new("ph:piggy-bank", source.note.presence || "Piggy loan", "#{date}, piggy loan", text,
        signed.nil? ? "" : signed.negative? ? "neg" : "pos", nil)
    when "write_off"
      # A memo entry: no cash moved, so the amount carries no sign and an undo
      # leaves it alone.
      w = source.write_off
      EntryRow.new("ph:handshake", "#{name.(w&.debtor_envelope_id)} forgiven",
        "#{date}, debt to #{name.(w&.creditor_envelope_id)} let go", fmt.(w&.amount_cents.to_i), "", source.note)
    else
      from = source.envelope_postings.find { |p| p.amount_cents.negative? }
      to = source.envelope_postings.find { |p| p.amount_cents.positive? }
      to_env = envelopes[to&.account_id.to_i]
      icon = source.kind == "settle" ? "ph:handshake" : to_env&.piggy? ? "ph:piggy-bank" : "ph:arrows-left-right"
      amount = to&.amount_cents.to_i
      text, tone = fmt.(amount), ""
      if context
        if from&.account_id.to_i == context.id then text, tone = "-#{text}", "neg" else text, tone = "+#{text}", "pos" end
      end
      EntryRow.new(icon, "#{name.(from&.account_id)} to #{name.(to&.account_id)}", "#{date}, #{source.kind == "settle" ? "squared up" : "moved cash"}", text, tone, source.note)
    end

    return row unless entry.reversal?
    undo = row.amount
    undo = undo.start_with?("-") ? undo.delete_prefix("-") : "-#{undo.delete_prefix("+")}" if undo.start_with?("-", "+")
    EntryRow.new("ph:arrow-counter-clockwise", "Undo: #{row.title}", "#{date}, undone", undo, "", row.note)
  end

  # One short name for an entry outside the ledger list (a bill's payments):
  # the member's own note, else what it was for, else its kind. Never blank.
  def entry_label(entry)
    entry.note.presence || entry.spend&.budget_envelope&.name || entry.kind.humanize
  end
end
