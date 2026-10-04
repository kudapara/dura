# Nightly: recompute every envelope balance from postings and compare with the
# cache. Drift is logged and reported; with repair: true it is also corrected.
class LedgerVerifyJob < ApplicationJob
  queue_as :default

  Drift = Data.define(:household_id, :envelope_id, :cached_cents, :computed_cents)

  def perform(repair: false)
    drifts = find_drifts
    unbalanced = unbalanced_entry_ids
    drifts.each do |d|
      Rails.logger.error({ event: "ledger.drift", **d.to_h }.to_json)
      Rails.error.report(RuntimeError.new("Ledger drift on envelope #{d.envelope_id}"), context: d.to_h, handled: true)
      Envelope.where(id: d.envelope_id).update_all(balance_cents: d.computed_cents) if repair
    end
    if unbalanced.any?
      Rails.logger.error({ event: "ledger.unbalanced_entries", entry_ids: unbalanced }.to_json)
      Rails.error.report(RuntimeError.new("Unbalanced ledger entries"), context: { entry_ids: unbalanced }, handled: true)
    end
    Rails.logger.info({ event: "ledger.verified", drifts: drifts.size, unbalanced: unbalanced.size }.to_json)
    drifts
  end

  private
    def find_drifts
      rows = ActiveRecord::Base.connection.select_rows(<<~SQL)
        SELECT e.household_id, e.id, e.balance_cents, COALESCE(SUM(p.amount_cents), 0)
        FROM envelopes e
        LEFT JOIN postings p ON p.household_id = e.household_id AND p.account_type = 'Envelope' AND p.account_id = e.id::text
        GROUP BY e.household_id, e.id, e.balance_cents
        HAVING e.balance_cents <> COALESCE(SUM(p.amount_cents), 0)
      SQL
      rows.map { |h, id, cached, computed| Drift.new(household_id: h.to_i, envelope_id: id.to_i, cached_cents: cached.to_i, computed_cents: computed.to_i) }
    end

    def unbalanced_entry_ids
      Posting.group(:entry_id).having("SUM(amount_cents) <> 0").pluck(:entry_id)
    end
end
