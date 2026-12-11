module Api
  module V1
    # This month's plan: expected income, bills still due, what is left after
    # commitments, and the warnings. A plan, not a balance.
    class PlansController < HouseholdController
      def show
        at = month_param || Time.current
        month = Planning::Month.new(household, at: at).prepare!
        render_data(serializer.plan(month))
      end

      private
        def month_param
          return unless params[:month].to_s.match?(/\A\d{4}-\d{2}\z/)
          y, m = params[:month].split("-").map(&:to_i)
          household.zone.local(y, m, household.month_start_day) + 1.hour
        end
    end
  end
end
