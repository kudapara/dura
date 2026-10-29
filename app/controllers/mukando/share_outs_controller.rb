# The share-out (F5, R27, R42, R43, M8, M19). Every member sees each line and
# how it is made up; the keeper finalises it, and each member then confirms
# what she received. A negative line ("still owes") blocks finalising until
# she pays it, or until a write-off the keeper records is confirmed by the
# members who bear it (M19, M21). Nothing about a debt is automated.
module Mukando
  class ShareOutsController < BaseController
    before_action :set_group
    before_action :require_keeper!, only: %i[create write_off]

    def show
      @keeper = group.keeper_member_id == me.id
      @cycle = group.open_cycle
      @closed = group.cycles.reorder(number: :desc).find_by(status: "closed") unless @cycle
      return unless @cycle || @closed
      @book = group.book
      if @cycle
        @cycle_book = @book.cycle(@cycle)
        @share_out = @cycle_book.share_out
        @lines = @share_out.lines
        @ready = group.today >= @cycle.ends_on
        @waiting_count = @book.waiting.size
        # M21 #3: the payment plan finalising will record, once nobody owes.
        @plan = PaymentPlan.new(@book, @share_out.payable_lines) if @ready && @share_out.owing_lines.none?
      else
        @lines = Array(@closed.share_out&.dig("lines"))
        @people = group.members.where(id: @lines.map { it["member_id"] }).index_by(&:id)
        @paid = @closed.entries.standing.where(kind: "share_out").includes(:confirmations, :from_location).group_by(&:member_id)
        @write_offs = @closed.entries.confirmed.where(kind: "write_off").includes(confirmations: :member).index_by(&:member_id)
      end
    end

    def create
      FinaliseShareOut.call(group: group, user: Current.user)
      redirect_to mukando_group_share_out_path(group), status: :see_other,
        notice: "The share-out is final and the cycle has closed. Each member now confirms what she received."
    end

    def write_off
      entry = RecordWriteOff.call(group: group, user: Current.user, member_id: params[:member_id], note: params[:note])
      waiting = entry.confirmations.select(&:pending?).map { it.member.display_name }
      counts = waiting.any? ? "It counts once #{waiting.to_sentence} #{waiting.size == 1 ? "agrees" : "agree"}." : "Only you bear it, so it counts now."
      redirect_to mukando_group_share_out_path(group), status: :see_other,
        notice: "Recorded the write-off of #{gmoney(entry.amount_cents)} for #{entry.member.display_name}. #{counts}"
    end
  end
end
