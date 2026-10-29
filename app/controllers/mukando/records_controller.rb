# The keeper's Record sheet (M14): one place for everything she records.
# First "What happened?", then that kind's form. This slice records
# contributions and payouts (F3) and adds the places money is kept, which
# both need (K3, R28, R29). Loans, repayments and handovers join in S3.
#
#   GET  record?kind=contribution|payout|location   the sheet
#   POST record (kind=...)                          the matching service
module Mukando
  class RecordsController < BaseController
    KINDS = %w[contribution payout location].freeze

    before_action :set_group, :require_keeper!
    before_action :prepare

    def show
    end

    def create
      notice = case @kind
      when "contribution" then record_contribution
      when "payout" then record_payout
      when "location" then add_location
      else raise Error, "Pick what happened."
      end
      redirect_to mukando_group_path(group), notice: notice, status: :see_other
    rescue Mukando::Error => e
      @error = e.message
      render :show, status: :unprocessable_entity
    end

    private
      def prepare
        @kind = KINDS.include?(params[:kind]) ? params[:kind] : nil
        @cycle = group.open_cycle
        @kind = nil if @cycle.nil? && @kind != "location"
        @values = params.fetch(:record, {}).permit(:member_id, :month_index, :location_id, :round_amount, :savings_amount,
          :amount, :occurred_on, :note, :holder_member_id, :location_kind, :label).to_h.with_indifferent_access
        @locations = group.locations.usable.includes(:holder_member).order(:id).to_a
        @members = group.active_members.includes(:user).to_a
        return unless @cycle
        @cycle_book = group.book.cycle(@cycle)
        @month_index = (@values[:month_index].presence || @cycle.current_month_index || 0).to_i
        # C-6: a member who withdrew stays in the list for what settles her cycle.
        @participants = @cycle_book.participants.select { it.active? || it.settling_only? }
      end

      def record_contribution
        entry = RecordContribution.call(group: group, user: Current.user, member_id: @values[:member_id],
          month_index: @values[:month_index], location_id: @values[:location_id],
          round_cents: cents_param(@values[:round_amount]) || 0, savings_cents: cents_param(@values[:savings_amount]) || 0,
          occurred_on: @values[:occurred_on], note: @values[:note])
        "Recorded #{gmoney(entry.amount_cents)} from #{entry.member.display_name}. #{waiting_line(entry)}"
      end

      def record_payout
        entry = RecordPayout.call(group: group, user: Current.user, month_index: @values[:month_index],
          location_id: @values[:location_id], amount_cents: cents_param(@values[:amount]),
          occurred_on: @values[:occurred_on], note: @values[:note])
        "Recorded the #{gmoney(entry.amount_cents)} payout to #{entry.member.display_name}. #{waiting_line(entry)}"
      end

      def add_location
        location = AddLocation.call(group: group, user: Current.user, holder_member_id: @values[:holder_member_id],
          kind: @values[:location_kind], label: @values[:label])
        "Added #{location.label}."
      end

      def waiting_line(entry)
        entry.confirmed? ? "It counts now." : "It counts once #{entry.member.display_name} confirms it."
      end
  end
end
