module Bills
  # Skip one due date ("not this time"). It is a decision, not money: nothing
  # moves and the occurrence stops counting as due. Only an occurrence with
  # nothing paid can be skipped, so a part payment is never hidden.
  class Skip
    def self.call(occurrence:, skip: true)
      if skip
        if occurrence.paid_cents.positive?
          raise Ledger::Error, "Something is already paid on this one. Undo that spend first."
        end
        occurrence.update!(skipped_at: occurrence.skipped_at || Time.current)
      else
        occurrence.update!(skipped_at: nil)
      end
      occurrence
    end
  end
end
