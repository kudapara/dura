# R24 / D-8: the keeper corrects a disputed (or wrong) entry by reversing it
# and recording the right one; nothing is edited in place. After a reversal
# the Record sheet opens on the same kind, filled in from the reversed entry,
# so "record it again" is one change and a tap (or she just closes it if
# nothing happened).
module Mukando
  class EntriesController < BaseController
    before_action :set_group, :require_keeper!

    def reverse
      entry = group.entries.find(params[:id])
      Reverse.call(entry: entry, user: Current.user, note: params[:note])
      notice = "Reversed: #{entry.label}."
      if (kind, values = re_record(entry))
        redirect_to mukando_group_record_path(group, kind: kind, record: values), status: :see_other,
          notice: "#{notice} If something did happen, put it right below and record it again."
      elsif entry.kind == "write_off"
        redirect_to mukando_group_share_out_path(group), status: :see_other, notice: notice
      else
        redirect_to mukando_group_path(group), status: :see_other, notice: notice
      end
    end

    private
      def money(cents) = Money.to_input(cents)

      def re_record(e)
        common = { occurred_on: e.occurred_on.iso8601, note: e.note }
        case e.kind
        when "contribution"
          [ "contribution", common.merge(member_id: e.member_id, month_index: e.month_index, location_id: e.to_location_id,
            round_amount: money(e.round_cents), savings_amount: money(e.savings_cents)) ]
        when "payout" then [ "payout", common.merge(month_index: e.month_index, location_id: e.from_location_id, amount: money(e.amount_cents)) ]
        when "loan_out" then [ "loan", common.merge(member_id: e.member_id, location_id: e.from_location_id, amount: money(e.amount_cents)) ]
        when "loan_repayment" then [ "repayment", common.merge(loan_id: e.loan_id, location_id: e.to_location_id, amount: money(e.amount_cents)) ]
        when "handover"
          [ "handover", common.merge(from_location_id: e.from_location_id, to_location_id: e.to_location_id, amount: money(e.amount_cents)) ]
        when "share_out" then [ "share_out", { member_id: e.member_id, location_id: e.from_location_id, amount: money(e.amount_cents) } ]
        end
      end
  end
end
