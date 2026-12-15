module Ious
  Iou = Data.define(:debtor_id, :creditor_id, :amount_cents)

  # IOUs are derived, never stored (PRD §5.2):
  #   owes(A→B) = spends where budget=A and cash=B − settles from A to B,
  # then netted per pair. One grouped query.
  class Calculator
    SQL = <<~SQL.freeze
      WITH flows AS (
        SELECT s.budget_envelope_id AS debtor_id, s.cash_envelope_id AS creditor_id, s.amount_cents AS amount
        FROM spends s
        JOIN entries e ON e.id = s.entry_id
        WHERE s.household_id = :household_id
          AND e.voided_at IS NULL
          AND s.budget_envelope_id <> s.cash_envelope_id
        UNION ALL
        SELECT neg.account_id::bigint, pos.account_id::bigint, -pos.amount_cents
        FROM entries e
        JOIN postings neg ON neg.entry_id = e.id AND neg.account_type = 'Envelope' AND neg.amount_cents < 0
        JOIN postings pos ON pos.entry_id = e.id AND pos.account_type = 'Envelope' AND pos.amount_cents > 0
        WHERE e.household_id = :household_id
          AND e.kind = 'settle'
          AND e.voided_at IS NULL
          AND e.reversed_entry_id IS NULL
        UNION ALL
        SELECT w.debtor_envelope_id, w.creditor_envelope_id, -w.amount_cents
        FROM write_offs w
        JOIN entries e ON e.id = w.entry_id
        WHERE w.household_id = :household_id
          AND e.voided_at IS NULL
          AND e.reversed_entry_id IS NULL
      ), netted AS (
        SELECT LEAST(debtor_id, creditor_id) AS lo, GREATEST(debtor_id, creditor_id) AS hi,
               SUM(CASE WHEN debtor_id < creditor_id THEN amount ELSE -amount END) AS net
        FROM flows
        GROUP BY 1, 2
      )
      SELECT CASE WHEN net > 0 THEN lo ELSE hi END AS debtor_id,
             CASE WHEN net > 0 THEN hi ELSE lo END AS creditor_id,
             ABS(net) AS amount_cents
      FROM netted
      JOIN envelopes lo_env ON lo_env.id = netted.lo
      JOIN envelopes hi_env ON hi_env.id = netted.hi
      WHERE net <> 0
        -- R14 / AE6: an IOU exists only between envelopes of one currency.
        -- A mixed pair (only possible from a bad import) is never an amount.
        AND lo_env.currency_code = hi_env.currency_code
      ORDER BY amount_cents DESC, debtor_id, creditor_id
    SQL

    def initialize(household)
      @household = household
    end

    def call
      @ious ||= ApplicationRecord.connection.select_all(
        ApplicationRecord.sanitize_sql([ SQL, household_id: @household.id ])
      ).map { |r| Iou.new(debtor_id: r["debtor_id"].to_i, creditor_id: r["creditor_id"].to_i, amount_cents: r["amount_cents"].to_i) }
    end
    alias_method :all, :call

    # Net amount debtor currently owes creditor (0 if none or reversed).
    def owed(debtor_id, creditor_id)
      call.find { |i| i.debtor_id == debtor_id.to_i && i.creditor_id == creditor_id.to_i }&.amount_cents || 0
    end
  end
end
