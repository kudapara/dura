module Mukando
  # F3 / M5 / R29: the keeper records the month's pot leaving a location for
  # that month's recipient, who confirms receipt. The pot is the round money
  # actually confirmed for that month; a late round payment, once confirmed,
  # can be paid out to the same recipient afterwards.
  class RecordPayout < Base
    attr_reader :group, :user

    def initialize(group:, user:, month_index:, location_id:, amount_cents: nil, occurred_on: nil, note: nil)
      @group, @user = group, user
      @month_index, @location_id, @amount_cents = month_index.to_i, location_id, amount_cents
      @occurred_on, @note = occurred_on, note
    end

    private
      def perform
        keeper!
        cycle = open_cycle!
        raise Error, "Pick a month of this cycle." unless cycle.month_indexes.cover?(@month_index)
        recipient = cycle.recipient(@month_index)
        active_member!(recipient.id, settling: true) # C-6: the payout due to her settles the cycle
        month = group.book.cycle(cycle).month(@month_index)
        amount = @amount_cents.nil? ? month.left_cents : amount!(@amount_cents)
        if amount <= 0 || amount > month.left_cents
          raise Error, "Month #{@month_index + 1}'s pot has #{fmt([ month.left_cents, 0 ].max)} confirmed and not yet paid out."
        end
        location = location!(@location_id)
        covers!(location, amount)
        record!(involved: [ recipient ], kind: "payout", cycle: cycle, member: recipient, month_index: @month_index,
          amount_cents: amount, from_location: location, occurred_on: date!(@occurred_on), note: @note)
      end
  end
end
