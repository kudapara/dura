module Bills
  # One due date, on its own ("this one"): its amount changes and nothing else.
  # A paid occurrence can't be edited; a part-paid one can't go below what is
  # already paid.
  class EditOccurrence
    def self.call(occurrence:, amount_cents:)
      raise Ledger::Error, "This one is paid. Undo the spend to change it." if occurrence.paid?
      unless amount_cents.is_a?(Integer) && amount_cents.positive?
        raise Ledger::Error, "Amount must be more than zero."
      end
      if amount_cents < occurrence.paid_cents
        raise Ledger::Error, "That's less than the #{occurrence.household.format_money(occurrence.paid_cents)} already paid on this one."
      end
      occurrence.update!(amount_cents: amount_cents)
      occurrence
    end
  end
end
