# The keeper's Record sheet (M14): one place for everything she records.
# First "What happened?", then that kind's form.
#
#   GET  record?kind=...   the sheet (values in record[...] pre-fill it, so
#                          "Record it again" after a reversal starts from
#                          what was there, R24)
#   POST record (kind=...) the matching service
#
# Kinds: contribution, payout (F3); loan, repayment, handover (F4); location
# (K3); share_out (re-recording a reversed share-out line, F5).
#
# A loan is two steps: the form, then "Check the loan" with the L-1 lines and,
# above 5% a year, Legal's P2 warning (C-1), worked out by running RecordLoan
# in a rolled-back transaction (same refusals, nothing saved); then record.
module Mukando
  class RecordsController < BaseController
    CYCLE_KINDS = %w[contribution payout loan repayment].freeze
    KINDS = (CYCLE_KINDS + %w[handover location share_out]).freeze

    before_action :set_group, :require_keeper!
    before_action :prepare

    def show
    end

    def create
      notice = case @kind
      when "contribution" then record_contribution
      when "payout" then record_payout
      when "loan" then return (record_loan)
      when "repayment" then record_repayment
      when "handover" then record_handover
      when "share_out" then record_share_out
      when "location" then add_location
      else raise Error, "Pick what happened."
      end
      redirect_to mukando_group_path(group), notice: notice, status: :see_other
    rescue Mukando::Error => e
      @error = e.message
      @loan_preview = nil
      render :show, status: :unprocessable_entity
    end

    private
      def prepare
        @cycle = group.open_cycle
        @last_cycle = group.latest_cycle
        @kind = KINDS.include?(params[:kind]) ? params[:kind] : nil
        @kind = nil if @cycle.nil? && CYCLE_KINDS.include?(@kind)
        @kind = nil if @kind == "handover" && @last_cycle.nil?
        @kind = nil if @kind == "share_out" && !(@last_cycle&.closed? && @last_cycle.share_out)
        @values = params.fetch(:record, {}).permit(:member_id, :month_index, :location_id, :round_amount, :savings_amount,
          :amount, :occurred_on, :note, :holder_member_id, :location_kind, :label, :loan_id, :from_location_id,
          :to_location_id, :checked).to_h.with_indifferent_access
        @locations = group.locations.usable.includes(:holder_member).order(:id).to_a
        @members = group.active_members.includes(:user).to_a
        @book = group.book
        return unless @cycle
        @cycle_book = @book.cycle(@cycle)
        @month_index = (@values[:month_index].presence || @cycle.current_month_index || 0).to_i
        # C-6: a member who withdrew stays in the list for what settles her cycle.
        @participants = @cycle_book.participants.select { it.active? || it.settling_only? }
        @open_loans = @cycle_book.loans.select(&:open?)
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

      def loan_attrs
        { group: group, user: Current.user, member_id: @values[:member_id], principal_cents: cents_param(@values[:amount]),
          location_id: @values[:location_id], occurred_on: @values[:occurred_on], note: @values[:note] }
      end

      def record_loan
        if @values[:checked] != "1"
          @loan_preview = preview_loan
          return render(:show)
        end
        loan = RecordLoan.call(**loan_attrs)
        who = loan.borrower_member.display_name
        redirect_to mukando_group_loan_path(group, loan), status: :see_other,
          notice: "Recorded the #{gmoney(loan.principal_cents)} loan to #{who}. It counts once #{who} confirms it."
      end

      def preview_loan
        loan = nil
        ApplicationRecord.transaction do
          loan = RecordLoan.call(**loan_attrs)
          loan.borrower_member.display_name
          raise ActiveRecord::Rollback
        end
        loan
      end

      def record_repayment
        entry = RecordRepayment.call(group: group, user: Current.user, loan_id: @values[:loan_id],
          amount_cents: cents_param(@values[:amount]), location_id: @values[:location_id],
          occurred_on: @values[:occurred_on], note: @values[:note])
        "Recorded #{gmoney(entry.amount_cents)} repaid by #{entry.member.display_name}. #{waiting_line(entry)}"
      end

      def record_handover
        entry = RecordHandover.call(group: group, user: Current.user, from_location_id: @values[:from_location_id],
          to_location_id: @values[:to_location_id], amount_cents: cents_param(@values[:amount]),
          occurred_on: @values[:occurred_on], note: @values[:note])
        names = entry.confirmations.select(&:pending?).map { it.member.display_name }
        "Recorded the #{gmoney(entry.amount_cents)} handover from #{entry.from_location.label} to #{entry.to_location.label}. " +
          (names.any? ? "Both places change once #{names.to_sentence} confirm#{"s" if names.one?}." : "It counts now.")
      end

      def record_share_out
        entry = RecordShareOut.call(group: group, user: Current.user, cycle: @last_cycle, member_id: @values[:member_id],
          location_id: @values[:location_id], amount_cents: cents_param(@values[:amount]), note: @values[:note])
        "Recorded #{gmoney(entry.amount_cents)} share-out to #{entry.member.display_name}. #{waiting_line(entry)}"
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
