module Api
  module V1
    # Bills over the API: the plan (name, amount, due date, envelope, repeat)
    # and its due dates. Paying a due date is BillOccurrencesController#pay,
    # which records an ordinary spend. Nothing here moves money.
    class BillsController < HouseholdController
      before_action :set_bill, only: %i[show update destroy]

      # The month's totals plus every open due date grouped the way the Bills
      # page shows them. ?member=me|<user id> narrows the due dates to that
      # member's (responsible for, or paid towards) and makes totals theirs;
      # members always has everyone's figures (Bills::Month#figures_for).
      def index
        member_id = member_id_param(params[:member])
        month = Bills::Month.new(household, member_id: member_id).prepare!
        totals = month.totals
        bills = household.bills.active.includes(:envelope, :shares).ordered.to_a
        bills = bills.select { |b| b.responsible_user_ids(month.member_ids).include?(member_id) } if member_id
        render_data({
          month: { starts_on: month.range.begin.to_date.iso8601, ends_on: (month.range.end.to_date - 1).iso8601 },
          member_id: member_id,
          totals: {
            **serializer.amount(:committed, totals.committed_cents),
            **serializer.amount(:paid, totals.paid_cents),
            **serializer.amount(:still_due, totals.still_due_cents),
            **serializer.amount(:carried_over, month.carried_over_cents)
          },
          members: month.member_ids.map { |id| serializer.bill_figures(month, id) },
          **serializer.amount(:paid_by_others, month.others_paid_cents),
          # totals are the home currency's; never one figure across currencies.
          totals_by_currency: month.totals_by_currency.map do |code, t|
            { currency_code: code, **serializer.amount(:committed, t[:committed], code),
              **serializer.amount(:paid, t[:paid], code), **serializer.amount(:still_due, t[:still_due], code) }
          end,
          bills: serializer.bills(bills),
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
        occurrences = @bill.occurrences.includes(:household, bill: :shares, payments: { entry: %i[spend created_by] }).ordered
        render_data(serializer.bill(@bill).merge(occurrences: serializer.bill_occurrences(occurrences)))
      end

      def create
        bill = Bills::Create.call(household: household, user: Current.user, attributes: bill_attributes,
          responsibility: responsibility_param)
        render_data(fresh_serializer.bill(bill), status: :created)
      end

      # The whole plan ("all future"). One due date is BillOccurrences#update.
      def update
        Bills::Edit.call(bill: @bill, attributes: bill_changes, responsibility: responsibility_param)
        render_data(fresh_serializer.bill(@bill))
      end

      # Archive, never delete: past due dates and their payments stay.
      def destroy
        @bill.update!(archived_at: Time.current)
        render_data(fresh_serializer.bill(@bill))
      end

      private
        def set_bill
          @bill = household.bills.includes(:envelope, :shares).find(params[:id])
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

        # Who pays it, when split is sent: everyone; equal with member_ids
        # (user ids, "me" for yourself); custom with shares, a list of
        # {user_id, amount | amount_cents} adding up to the amount. Another
        # household's person is a 404, a bad split a 422 (Bills::Responsibility).
        def responsibility_param
          return nil unless params.key?(:split)
          split = params[:split].to_s
          case split
          when "equal"
            { split: split, user_ids: Array(params[:member_ids]).map { |v| member_id_param(v) || raise(Api::BadRequest, "member_ids must be member ids or \"me\".") } }
          when "custom"
            shares = Array(params[:shares]).to_h do |share|
              share = share.respond_to?(:permit) ? share.permit(:user_id, :amount, :amount_cents) : ActionController::Parameters.new(share.to_h).permit(:user_id, :amount, :amount_cents)
              [ member_id_param(share[:user_id]) || raise(Api::BadRequest, "shares need a user_id."), cents_param(:amount, share) ]
            end
            { split: split, shares: shares }
          else
            { split: split }
          end
        end

        def date_param!(name)
          Date.iso8601(params.require(name).to_s)
        rescue Date::Error, ArgumentError
          raise Api::BadRequest, "#{name} must be a date like 2026-12-01."
        end
    end
  end
end
