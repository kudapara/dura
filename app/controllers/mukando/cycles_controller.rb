# Starting a cycle (R20, R37–R39, R44, M5–M7, C-2): the keeper sets the
# amounts, the loan charge and the payout order, reads the rules back in
# plain words, then starts it. The rules can't change once it runs.
#
#   GET  new      the form (no rate is ever pre-filled or suggested, L-5)
#   POST preview  the rules in plain words (R20) and, with a charge above
#                 0, Legal's P2 cycle-start note and the T-5 tick (C-2)
#   POST create   Mukando::StartCycle
#
# The preview runs StartCycle inside a rolled-back transaction, so it
# refuses exactly what starting would refuse, and nothing is saved.
module Mukando
  class CyclesController < BaseController
    before_action :set_group, :require_keeper!
    before_action :prepare
    before_action -> { raise Error, "#{group.name} already has a cycle running." if group.open_cycle }

    def new
    end

    def preview
      @cycle = start!(acknowledged: true, dry_run: true)
      @charge_bps = @cycle.loan_charge_bps
      @order = @cycle.turns.sort_by(&:month_index).map { |t| [ t, @members.find { it.id == t.member_id } ] }
    rescue Mukando::Error => e
      @error = e.message
      render :new, status: :unprocessable_entity
    end

    def create
      start!(acknowledged: params[:loan_charge_acknowledged] == "1")
      redirect_to mukando_group_path(group), notice: "The cycle has started. Its rules are fixed until it ends.", status: :see_other
    rescue Mukando::Error => e
      @error = e.message
      render :new, status: :unprocessable_entity
    end

    private
      def prepare
        @members = group.active_members.includes(:user).to_a
        @values = params.fetch(:cycle, {}).permit(:round_amount, :savings_amount, :loan_charge, :month, order: {}).to_h.with_indifferent_access
        @months = (0..3).map { group.today.beginning_of_month.advance(months: it) }
      end

      # order: { member_id => month number (1-based) }, each number once.
      def ordered_ids
        given = @values.fetch(:order, {}).to_h { |id, n| [ id.to_i, n.to_i ] }
        raise Error, "Put every member in the payout order once." unless given.size == @members.size &&
          given.keys.sort == @members.map(&:id).sort
        raise Error, "Give each member a different month." unless given.values.sort == (1..@members.size).to_a
        given.sort_by { |_, n| n }.map(&:first)
      end

      def start!(acknowledged:, dry_run: false)
        charge = ::Loan.parse_rate(@values[:loan_charge])
        raise Error, "Enter the loan charge as a percentage, like 10 or 7.5." if charge.nil?
        savings = cents_param(@values[:savings_amount]) || 0
        attrs = { group: group, user: Current.user, round_cents: cents_param(@values[:round_amount]), savings_cents: savings,
                  loan_charge_bps: charge, month: @values[:month], order: ordered_ids, loan_charge_acknowledged: acknowledged }
        return StartCycle.call(**attrs) unless dry_run
        cycle = nil
        ApplicationRecord.transaction do
          cycle = StartCycle.call(**attrs)
          cycle.turns.load
          raise ActiveRecord::Rollback
        end
        cycle
      end
  end
end
