module Api
  # JSON shapes for shopping lists (docs/api.md, "Shopping list"). Kept apart
  # from Api::Serializer but built on it, so money is the same pair:
  # `estimate_cents` plus `estimate` as a display string. People are first
  # names only.
  class GrocerySerializer
    def initialize(household, snapshot: nil)
      @base = Api::Serializer.new(household, snapshot: snapshot)
      @household = household
    end

    def list(list, items: false)
      summary = Groceries::Summary.new(list, snapshot: @base.snapshot)
      envelope = summary.envelope
      data = {
        id: list.id, name: list.name, archived: list.archived?,
        envelope_id: list.envelope_id, envelope_name: list.envelope&.name,
        summary: {
          items_to_buy: summary.to_buy.size, items_ticked: summary.ticked.size,
          items_without_estimate: summary.unestimated_count,
          **amount(:still_to_buy, summary.still_to_buy_cents),
          **amount(:ticked_estimate, summary.ticked_estimate_cents),
          **amount(:envelope_cash_left, envelope && summary.cash_left_cents),
          **amount(:envelope_budget_left, summary.budget_left_cents),
          over_envelope_cash: summary.over_cash?, over_envelope_budget: summary.over_budget?,
          estimates_are_not_quotes: true
        }
      }
      data[:items] = summary.open_items.map { item(it) } if items
      data
    end

    def item(i)
      {
        id: i.id, list_id: i.grocery_list_id, name: i.name, quantity: i.quantity,
        aisle: i.aisle, aisle_name: i.aisle_label,
        **amount(:estimate, i.estimate_cents), estimate_source: i.estimate_source,
        added_by: person(i.added_by),
        claimed_by: i.claimed_by && person(i.claimed_by), claimed_at: time(i.claimed_at),
        ticked: i.ticked?, ticked_by: i.ticked_by && person(i.ticked_by), ticked_at: time(i.ticked_at),
        ticked_from_receipt_scan_id: i.receipt_scan_id,
        done: i.done?, done_at: time(i.done_at), entry_id: i.entry_id
      }
    end

    private
      def amount(name, cents) = @base.amount(name, cents)
      def person(user) = { id: user.id, first_name: user.display_name }
      def time(t) = t&.in_time_zone(@household.zone)&.iso8601
  end
end
