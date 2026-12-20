module Groceries
  # "Finish the shop": the ticked items become one ordinary spend, recorded by
  # Ledger::RecordSpend (the list never writes to the ledger itself), against
  # the list's envelope unless another is picked. The ticked items are then
  # marked done and linked to that entry; unticked ones stay for next time.
  # The list row is locked, so a double tap records the shop once.
  class FinishShop
    def self.call(...) = new(...).call

    def initialize(list:, user:, amount_cents:, budget_envelope_id: nil, cash_envelope_id: nil, note: nil,
                   receipt: nil, occurred_at: nil)
      @list = list
      @user = user
      @amount_cents = amount_cents
      @budget_envelope_id = budget_envelope_id.presence || list.envelope_id
      @cash_envelope_id = cash_envelope_id.presence
      @note = note
      @receipt = receipt
      @occurred_at = occurred_at
    end

    def call
      entry = bought = nil
      ApplicationRecord.transaction do
        @list.lock!
        items = @list.items.open.ticked.ordered.to_a
        raise Groceries::Error, "Tick what you bought first." if items.empty?
        raise Groceries::Error, "Pick the envelope this shop comes from." if @budget_envelope_id.blank?

        entry = Ledger::RecordSpend.call(household: @list.household, user: @user,
          budget_envelope_id: @budget_envelope_id, cash_envelope_id: @cash_envelope_id,
          amount_cents: @amount_cents, note: @note.presence || self.class.note_for(@list, items),
          receipt: @receipt, occurred_at: @occurred_at)
        @list.items.where(id: items.map(&:id)).update_all(done_at: Time.current, entry_id: entry.id, updated_at: Time.current)
        bought = items
      end
      record_purchase_lines(entry, bought)
      Broadcaster.after_commit(@list, actor: @user, message: "finished the shop for #{@list.name}")
      entry
    end

    # What was bought, for the household's catalogue. Best effort and after
    # the commit: the shop is recorded whatever happens here.
    def record_purchase_lines(entry, items)
      Catalogue::RecordShop.call(entry: entry, items: items)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { entry_id: entry.id })
    end

    # "Groceries: Bread, Milk x2, Rice" (500 characters at most, like a note).
    def self.note_for(list, items)
      names = items.map(&:name).tally.map { |name, n| n > 1 ? "#{name} x#{n}" : name }.join(", ")
      "#{list.name}: #{names}".truncate(500)
    end
  end
end
