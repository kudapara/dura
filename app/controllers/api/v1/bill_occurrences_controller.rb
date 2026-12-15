module Api
  module V1
    # A bill's due dates: pay one (a normal spend from the bill's envelope,
    # Bills::Pay), skip one, match an existing spend, or change one's amount.
    class BillOccurrencesController < HouseholdController
      before_action :set_bill
      before_action :set_occurrence, only: %i[update pay skip unskip match]

      def index
        Bills::Occurrences.ensure_for(household, from: @bill.due_on,
          to: [ household.today + 7, household.month_range.end.to_date ].max)
        render_data(serializer.bill_occurrences(@bill.occurrences.includes(:household, bill: :shares, payments: { entry: %i[spend created_by] }).ordered))
      end

      # "This one": only this due date's amount changes.
      def update
        Bills::EditOccurrence.call(occurrence: @occurrence, amount_cents: require_cents!(:amount))
        render_data(fresh_serializer.bill_occurrence(@occurrence))
      end

      def pay
        entry = Bills::Pay.call(household: household, user: Current.user, occurrence_id: @occurrence.id,
          amount_cents: cents_param(:amount), note: params[:note])
        @occurrence.reload
        render_write(entry, extra: { occurrence: fresh_serializer.bill_occurrence(@occurrence) })
      end

      def skip
        Bills::Skip.call(occurrence: @occurrence, skip: true)
        render_data(fresh_serializer.bill_occurrence(@occurrence))
      end

      def unskip
        Bills::Skip.call(occurrence: @occurrence, skip: false)
        render_data(fresh_serializer.bill_occurrence(@occurrence))
      end

      # Link a spend that was already recorded. Nothing moves.
      def match
        Bills::Match.call(household: household, user: Current.user, occurrence_id: @occurrence.id,
          entry_id: params.require(:entry_id), amount_cents: cents_param(:amount))
        render_data(fresh_serializer.bill_occurrence(@occurrence))
      end

      private
        def set_bill
          @bill = household.bills.find(params[:bill_id])
        end

        def set_occurrence
          @occurrence = @bill.occurrences.find(params[:id])
        end
    end
  end
end
