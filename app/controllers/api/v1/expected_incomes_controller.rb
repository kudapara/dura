module Api
  module V1
    # Expected income over the API: the plan (name, amount, funding source,
    # expected date, repeat) and its dates. Receiving a date is in
    # ExpectedIncomeOccurrencesController; nothing here moves money.
    class ExpectedIncomesController < HouseholdController
      before_action :set_income, only: %i[show update destroy]

      def index
        ensure_occurrences
        incomes = household.expected_incomes.active.includes(:funding_source).ordered
        render_data({
          incomes: serializer.expected_incomes(incomes),
          occurrences: serializer.expected_income_occurrences(open_occurrences)
        })
      end

      def show
        ensure_occurrences(for_income: @income)
        occurrences = @income.occurrences.includes(:household, :expected_income, :received_entry).ordered
        render_data(serializer.expected_income(@income).merge(occurrences: serializer.expected_income_occurrences(occurrences)))
      end

      def create
        income = household.expected_incomes.create!(income_attributes.merge(created_by: Current.user))
        ExpectedIncomes::Occurrences.ensure_for(household, from: income.expected_on, to: household.month_range.end.to_date + 1.month)
        render_data(fresh_serializer.expected_income(income), status: :created)
      end

      def update
        @income.update!(income_changes)
        ExpectedIncomes::Occurrences.ensure_for(household, from: @income.expected_on, to: household.month_range.end.to_date + 1.month)
        render_data(fresh_serializer.expected_income(@income))
      end

      # Archive, never delete: received dates keep pointing at their cash-ins.
      def destroy
        @income.update!(archived_at: Time.current)
        render_data(fresh_serializer.expected_income(@income))
      end

      private
        def set_income
          @income = household.expected_incomes.includes(:funding_source).find(params[:id])
        end

        def ensure_occurrences(for_income: nil)
          from = [ household.today - 1.month, for_income&.expected_on ].compact.min
          ExpectedIncomes::Occurrences.ensure_for(household, from: from, to: household.today + 60)
        end

        def open_occurrences
          household.expected_income_occurrences.includes(:expected_income, :received_entry)
            .where(expected_on: (household.today - 1.month)..(household.today + 60)).ordered.select(&:open?)
        end

        def income_attributes
          {
            name: params.require(:name),
            funding_source_id: household.funding_sources.find(params.require(:funding_source_id)).id,
            amount_cents: require_cents!(:amount),
            expected_on: date_param!(:expected_on),
            repeat: params[:repeat].presence || "none",
            note: params[:note],
            currency_code: params[:currency_code].presence&.upcase
          }
        end

        def income_changes
          changes = {}
          changes[:name] = params[:name] if params.key?(:name)
          changes[:funding_source_id] = household.funding_sources.find(params[:funding_source_id]).id if params.key?(:funding_source_id)
          changes[:amount_cents] = cents_param(:amount) if params[:amount].present? || params[:amount_cents].present?
          changes[:expected_on] = date_param!(:expected_on) if params[:expected_on].present?
          changes[:repeat] = params[:repeat] if params.key?(:repeat)
          changes[:note] = params[:note] if params.key?(:note)
          changes[:currency_code] = params[:currency_code].presence&.upcase if params.key?(:currency_code)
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
