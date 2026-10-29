module Mukando
  # F3 / M5 / R21 / R29: the keeper records a member's contribution for a
  # month and the location it landed in, split into its round part (for that
  # month's recipient) and its savings part (for the pool). Late payments are
  # recorded against the month they belong to. Part payments are fine; more
  # than the month's rule is not. The contributor confirms (R22).
  class RecordContribution < Base
    attr_reader :group, :user

    # round_cents / savings_cents default to what is still unrecorded for
    # that month (the whole contribution, usually).
    def initialize(group:, user:, member_id:, month_index:, location_id:, round_cents: nil, savings_cents: nil,
                   occurred_on: nil, note: nil)
      @group, @user = group, user
      @member_id, @month_index, @location_id = member_id, month_index.to_i, location_id
      @round_cents, @savings_cents, @occurred_on, @note = round_cents, savings_cents, occurred_on, note
    end

    private
      def perform
        keeper!
        cycle = open_cycle!
        member = participant!(cycle, @member_id, settling: true)
        raise Error, "Pick a month of this cycle." unless cycle.month_indexes.cover?(@month_index)
        # C-6: after withdrawal only missed (already due) months can be settled.
        if member.withdrawn? && cycle.due_on(@month_index) > today
          raise Error, "#{member.display_name} has withdrawn from the group. Only months already due can be recorded for her."
        end
        location = location!(@location_id)
        cycle_book = group.book.cycle(cycle)
        round_left = cycle_book.part_unrecorded_cents(member.id, @month_index, :round)
        savings_left = cycle_book.part_unrecorded_cents(member.id, @month_index, :savings)
        round = @round_cents.nil? ? round_left : @round_cents.to_i
        savings = @savings_cents.nil? ? savings_left : @savings_cents.to_i
        raise Error, "Amounts can't be negative." if round.negative? || savings.negative?
        raise Error, "#{member.display_name} has nothing left to pay for month #{@month_index + 1}." if round + savings <= 0
        if round > round_left || savings > savings_left
          raise Error, "That's more than #{member.display_name} still owes for month #{@month_index + 1} " \
            "(#{fmt(round_left)} round, #{fmt(savings_left)} savings)."
        end
        record!(involved: [ member ], kind: "contribution", cycle: cycle, member: member, month_index: @month_index,
          amount_cents: round + savings, round_cents: round, savings_cents: savings, to_location: location,
          occurred_on: date!(@occurred_on), note: @note)
      end
  end
end
