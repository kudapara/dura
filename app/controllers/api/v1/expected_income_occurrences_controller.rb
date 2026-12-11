module Api
  module V1
    # An expected income's pay dates: list them, mark one received by a
    # cash-in, or unlink it. The cash-in already moved the money.
    class ExpectedIncomeOccurrencesController < HouseholdController
      before_action :set_income
      before_action :set_occurrence, only: %i[receive unreceive]

      def index
        ExpectedIncomes::Occurrences.ensure_for(household, from: @income.expected_on, to: household.today + 60)
        render_data(serializer.expected_income_occurrences(
          @income.occurrences.includes(:household, :expected_income, :received_entry).ordered
        ))
      end

      def receive
        entry = household.entries.find(params.require(:entry_id))
        ExpectedIncomes::Match.link(occurrence: @occurrence, entry: entry)
        render_data(fresh_serializer.expected_income_occurrence(@occurrence.reload))
      end

      def unreceive
        ExpectedIncomes::Match.unlink(@occurrence)
        render_data(fresh_serializer.expected_income_occurrence(@occurrence.reload))
      end

      private
        def set_income
          @income = household.expected_incomes.find(params[:expected_income_id])
        end

        def set_occurrence
          @occurrence = @income.occurrences.find(params[:id])
        end
    end
  end
end
