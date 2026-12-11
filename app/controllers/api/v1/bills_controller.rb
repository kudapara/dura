module Api
  module V1
    # Bills over the API: the plan (name, amount, due date, envelope, repeat)
    # and its due dates. Paying a due date is BillOccurrencesController#pay,
    # which records an ordinary spend. Nothing here moves money.
    class BillsController < HouseholdController
      before_action :set_bill, only: %i[show update destroy]

      # The month's totals plus every open due date grouped the way the Bills
      # page shows them.
      def index
        month = Bills::Month.new(household).prepare!
        render_data({
          month: { starts_on: month.range.begin.to_date.iso8601, ends_on: (month.range.end.to_date - 1).iso8601 },
          totals: {
            **serializer.amount(:committed, month.committed_cents),
            **serializer.amount(:paid, month.paid_cents),
            **serializer.amount(:still_due, month.still_due_cents),
            **serializer.amount(:carried_over, month.carried_over_cents)
          },
          bills: serializer.bills(household.bills.active.includes(:envelope).ordered),
          occurrences: {
            overdue: serializer.bill_occurrences(month.overdue),
            due_soon: serializer.bill_occurrences(month.due_soon),
            later: serializer.bill_occurrences(month.later),
            paid: serializer.bill_occurrences(month.paid),
            skipped: serializer.bill_occurrences(month.skipped)
          }
        })
      end

      def show
        ensure_occurrences
        occurrences = @bill.occurrences.includes(:household, :bill, payments: { entry: :spend }).ordered
        render_data(serializer.bill(@bill).merge(occurrences: serializer.bill_occurrences(occurrences)))
      end

      def create
        bill = household.bills.create!(bill_attributes.merge(created_by: Current.user))
        Bills::Occurrences.ensure_for(household, from: bill.due_on, to: household.month_range.end.to_date + 1.month)
        render_data(fresh_serializer.bill(bill), status: :created)
      end

      # The whole plan ("all future"). One due date is BillOccurrences#update.
      def update
        Bills::Edit.call(bill: @bill, attributes: bill_changes)
        render_data(fresh_serializer.bill(@bill))
      end

      # Archive, never delete: past due dates and their payments stay.
      def destroy
        @bill.update!(archived_at: Time.current)
        render_data(fresh_serializer.bill(@bill))
      end

      private
        def set_bill
          @bill = household.bills.includes(:envelope).find(params[:id])
        end

        def ensure_occurrences
          Bills::Occurrences.ensure_for(household, from: @bill.due_on,
            to: [ household.today + 7, household.month_range.end.to_date ].max)
        end

        def bill_attributes
          {
            name: params.require(:name),
            envelope_id: household.envelopes.find(params.require(:envelope_id)).id,
            amount_cents: require_cents!(:amount),
            due_on: date_param!(:due_on),
            repeat: params[:repeat].presence || "none",
            note: params[:note]
          }
        end

        def bill_changes
          changes = {}
          changes[:name] = params[:name] if params.key?(:name)
          changes[:envelope_id] = envelope_id_param(:envelope_id) if params.key?(:envelope_id)
          changes[:amount_cents] = cents_param(:amount) if params[:amount].present? || params[:amount_cents].present?
          changes[:due_on] = date_param!(:due_on) if params[:due_on].present?
          changes[:repeat] = params[:repeat] if params.key?(:repeat)
          changes[:note] = params[:note] if params.key?(:note)
          changes
        end

        def date_param!(name)
          Date.iso8601(params.require(name).to_s)
        rescue Date::Error, ArgumentError
          raise Api::BadRequest, "#{name} must be a date like 2026-12-01."
        end
    end
  end
end
