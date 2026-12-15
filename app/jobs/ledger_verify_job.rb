# Nightly: recompute every envelope balance from postings and compare with the
# cache. Drift is logged and reported; with repair: true it is also corrected.
# It also reports entries that don't net to zero in each currency (D5) and
# envelope postings in a currency other than the envelope's (R2). Those two are
# never repaired automatically: a person decides.
class LedgerVerifyJob < ApplicationJob
  queue_as :default

  Drift = Data.define(:household_id, :envelope_id, :cached_cents, :computed_cents)

  def perform(repair: false)
    drifts = find_drifts
    unbalanced = unbalanced_entry_ids
    mismatched = mismatched_currency_posting_ids
    drifts.each do |d|
      Rails.logger.error({ event: "ledger.drift", **d.to_h }.to_json)
      Rails.error.report(RuntimeError.new("Ledger drift on envelope #{d.envelope_id}"), context: d.to_h, handled: true)
      Envelope.where(id: d.envelope_id).update_all(balance_cents: d.computed_cents) if repair
    end
    if unbalanced.any?
      Rails.logger.error({ event: "ledger.unbalanced_entries", entry_ids: unbalanced }.to_json)
      Rails.error.report(RuntimeError.new("Unbalanced ledger entries"), context: { entry_ids: unbalanced }, handled: true)
    end
    if mismatched.any?
      Rails.logger.error({ event: "ledger.currency_mismatch", posting_ids: mismatched }.to_json)
      Rails.error.report(RuntimeError.new("Postings in another currency than their envelope"), context: { posting_ids: mismatched }, handled: true)
    end
    Rails.logger.info({ event: "ledger.verified", drifts: drifts.size, unbalanced: unbalanced.size, currency_mismatches: mismatched.size }.to_json)
    drifts
  end

  # Entries whose postings don't net to zero in some currency.
  def unbalanced_entry_ids
    Posting.group(:entry_id, :currency_code).having("SUM(amount_cents) <> 0").pluck(:entry_id).uniq
  end

  # Envelope postings in a currency other than the envelope's.
  def mismatched_currency_posting_ids
    Posting.joins("JOIN envelopes ON envelopes.household_id = postings.household_id AND envelopes.id::text = postings.account_id")
      .where(account_type: "Envelope").where("envelopes.currency_code <> postings.currency_code").pluck(:id)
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
end
