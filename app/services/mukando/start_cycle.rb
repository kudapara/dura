module Mukando
  # R20 / R37 / R39 / R44 / M5 / M6: the keeper starts a cycle with its rules
  # and the payout order. One month per member in the order; every active
  # member is in it. The rules can't change until the cycle closes.
  class StartCycle < Base
    attr_reader :group, :user

    # month: any date in the first month; the cycle starts on that month's
    # contribution day. order: member ids, first recipient first.
    # loan_charge_acknowledged: the keeper's T-5 tick, required when the
    # charge is above 0 (C-2); stored with its time and version.
    def initialize(group:, user:, round_cents:, savings_cents:, loan_charge_bps:, month:, order:, loan_charge_acknowledged: false)
      @group, @user = group, user
      @acknowledged = ActiveModel::Type::Boolean.new.cast(loan_charge_acknowledged)
      @round_cents, @savings_cents, @loan_charge_bps = round_cents, savings_cents, loan_charge_bps
      @month, @order = month, Array(order).map(&:to_i)
    end

    private
      def perform
        keeper!
        raise Error, "#{group.name} already has a cycle running." if group.open_cycle
        active_ids = group.active_members.pluck(:id)
        raise Error, "A cycle needs at least #{Group::MIN_MEMBERS} members." if active_ids.size < Group::MIN_MEMBERS
        unless @order.sort == active_ids.sort && @order.uniq.size == @order.size
          raise Error, "Put every member in the payout order once."
        end
        round = @round_cents.to_i
        savings = @savings_cents.to_i
        charge = @loan_charge_bps.to_i
        raise Error, "Enter the monthly amount for the round." unless round.positive?
        raise Error, "The savings amount can't be negative." if savings.negative?
        raise Error, "The loan charge must be between 0% and 100% of the amount borrowed." unless charge.between?(0, ::Loan::MAX_RATE_BPS)
        raise Error, "There's no loan charge without savings to lend from." if savings.zero? && charge.positive?
        raise Error, "Tick the box to confirm you've read the note about the loan charge." if charge.positive? && !@acknowledged

        first = date!(@month).change(day: group.contribution_day)
        cycle = group.cycles.create!(number: group.cycles.maximum(:number).to_i + 1, round_cents: round,
          savings_cents: savings, loan_charge_bps: charge, starts_on: first, months: @order.size, started_by_member: actor,
          loan_charge_acknowledged_at: (Time.current if charge.positive?),
          loan_charge_acknowledged_version: (LOAN_CHARGE_ACK_VERSION if charge.positive?))
        @order.each_with_index { |id, i| cycle.turns.create!(member_id: id, month_index: i) }
        cycle
      end
  end
end
