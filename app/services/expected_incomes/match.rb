module ExpectedIncomes
  # Links an arriving cash-in to the expected pay date it answers.
  #
  # A suggestion is by funding source and nearness in date (WINDOW days
  # either side). When exactly one date fits, recording the cash-in marks it
  # received on its own; when several do, the person picks. Nothing here moves
  # money: the cash-in is already in the ledger, this only answers "was it the
  # salary I was waiting for?".
  class Match
    WINDOW = 14

    class << self
      # Open occurrences near the cash-in's date from the same funding source
      # (a payment from another source is not this income). Nearest first.
      def candidates_for(household, entry)
        cash_in = entry.cash_in
        return [] unless cash_in
        date = entry.occurred_at.in_time_zone(household.zone).to_date
        Occurrences.ensure_for(household, from: date - WINDOW, to: date + WINDOW)
        household.expected_income_occurrences.includes(:expected_income, :received_entry)
          .joins(:expected_income)
          .where(expected_incomes: { funding_source_id: cash_in.funding_source_id, currency_code: cash_in.electronic_currency_code })
          .where(expected_on: (date - WINDOW)..(date + WINDOW))
          .select(&:open?)
          .sort_by { |o| [ (o.expected_on - date).abs, o.expected_on, o.id ] }
      end

      # The convenience path: only when a single date fits.
      def auto_apply(household, entry)
        candidates = candidates_for(household, entry)
        link(occurrence: candidates.first, entry: entry) if candidates.size == 1
      rescue Ledger::Error, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
        nil
      end

      def link(occurrence:, entry:)
        raise Ledger::Error, "Only a cash-in can answer expected income." unless entry.cash_in
        raise Ledger::Error, "That cash-in was undone." if entry.voided?
        raise Ledger::Error, "That income already arrived." if occurrence.received?
        if occurrence.expected_income.currency_code != entry.cash_in.electronic_currency_code
          raise Ledger::Error, "That cash-in arrived in another currency than this income."
        end
        unless occurrence.household_id == entry.household_id
          raise Ledger::Error, "That income belongs to another household."
        end
        if ExpectedIncomeOccurrence.joins(:received_entry)
            .where(received_entry_id: entry.id).where(entries: { voided_at: nil }).exists?
          raise Ledger::Error, "That cash-in is already matched to another expected income."
        end

        occurrence.update!(received_entry: entry)
      end

      def unlink(occurrence)
        occurrence.update!(received_entry: nil)
      end
    end
  end
end
