module Mukando
  # Derived balances for a group's book (M3). Nothing here is stored: every
  # figure is a sum over entries that still stand (not reversed, not
  # reversal markers).
  #
  #   location balance = confirmed money in - confirmed money out
  #   pool total       = confirmed inflows (contributions, repayments)
  #                      - confirmed outflows (payouts, loans out, share-outs)
  #
  # Handovers move money between two locations and leave the pool unchanged,
  # so the location balances always sum to the pool total (R30). Waiting
  # (pending or disputed) entries are reported apart and never change a
  # confirmed figure (R23).
  class Book
    attr_reader :group, :entries

    def initialize(group)
      @group = group
      @entries = group.entries.standing.includes(:member, :loan).to_a
    end

    def confirmed = @confirmed ||= entries.select(&:confirmed?)
    def waiting = @waiting ||= entries.select(&:waiting?)
    # M20 #2: waiting splits into pending (not answered yet) and disputed
    # (someone said it's wrong); screens show them apart.
    def pending = @pending ||= entries.select(&:pending?)
    def disputed = @disputed ||= entries.select(&:disputed?)

    # { location_id => cents } over confirmed entries (or any list given).
    def location_balances(list = confirmed)
      list.each_with_object(Hash.new(0)) do |e, h|
        h[e.to_location_id] += e.amount_cents if e.to_location_id
        h[e.from_location_id] -= e.amount_cents if e.from_location_id
      end
    end

    def balance_cents(location) = location_balances[location.id]
    def waiting_change_cents(location) = location_balances(waiting)[location.id]

    def pool_total_cents(list = confirmed)
      list.sum do |e|
        if Entry::INFLOWS.include?(e.kind) then e.amount_cents
        elsif Entry::OUTFLOWS.include?(e.kind) then -e.amount_cents
        else 0
        end
      end
    end

    def pool_waiting_cents = pool_total_cents(waiting)

    # What can still leave a location: its confirmed balance less anything
    # already recorded (but not yet confirmed) as leaving it.
    def available_cents(location)
      outgoing = waiting.select { it.from_location_id == location.id }.sum(&:amount_cents)
      balance_cents(location) - outgoing
    end

    # [location, confirmed, pending change, disputed change] for every
    # location, for screens (archived ones only while they still show money).
    def by_location(include_archived: false)
      balances, pending_changes, disputed_changes = location_balances, location_balances(pending), location_balances(disputed)
      group.locations.includes(:holder_member).order(:id).filter_map do |l|
        row = [ l, balances[l.id], pending_changes[l.id], disputed_changes[l.id] ]
        row if include_archived || l.archived_at.nil? || row.drop(1).any?(&:nonzero?)
      end
    end

    def cycle(cycle) = CycleBook.new(cycle, self)
  end
end
