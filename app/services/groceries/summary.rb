module Groceries
  # The list header: what is still to buy (sum of the estimates of open,
  # unticked items), how many have no estimate, and what is left in the
  # linked envelope, from the same figures the table shows (Ledger::Snapshot:
  # cash is the envelope's balance, budget left is budget minus this month's
  # spends). All plain integer cents; estimates are never a quote.
  class Summary
    attr_reader :list

    def initialize(list, snapshot: nil)
      @list = list
      @snapshot = snapshot
    end

    def open_items
      @open_items ||= list.items.open.includes(:added_by, :claimed_by, :ticked_by).ordered.to_a
    end

    def to_buy = open_items.reject(&:ticked?)
    def ticked = open_items.select(&:ticked?)

    def still_to_buy_cents = to_buy.sum { it.estimate_cents.to_i }
    def unestimated_count = to_buy.count { !it.estimate? }
    def ticked_estimate_cents = ticked.sum { it.estimate_cents.to_i }
    def ticked_unestimated_count = ticked.count { !it.estimate? }

    # Items to buy, grouped by aisle in the fixed aisle order.
    def by_aisle
      groups = to_buy.group_by(&:aisle)
      Aisles::KEYS.filter_map { |key| [ key, groups[key] ] if groups[key] }
    end

    def envelope
      return nil unless list.envelope && !list.envelope.archived?
      snapshot.envelope(list.envelope_id) || list.envelope
    end

    def snapshot
      @snapshot ||= Ledger::Snapshot.new(list.household)
    end

    def cash_left_cents = envelope&.balance_cents

    def budget_left_cents
      return nil unless envelope&.budget?
      envelope.monthly_budget_cents - snapshot.spent_cents(envelope)
    end

    # Gentle warnings, never a block: the estimate is more than the cash in
    # the envelope, or more than what is left of its budget this month.
    def over_cash? = envelope.present? && still_to_buy_cents.positive? && still_to_buy_cents > cash_left_cents
    def over_budget? = !budget_left_cents.nil? && still_to_buy_cents.positive? && still_to_buy_cents > budget_left_cents
  end
end
