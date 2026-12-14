module Api
  module V1
    # The payoff plan (Debts::Overview, Debts::Plan): outside debts plus the
    # Dura loans the household or the token's user owes. Estimates only.
    #
    #   GET   debt_plan?strategy=&extra=   a what-if; nothing is saved
    #   PATCH debt_plan  { strategy, extra }   saved for the household
    class DebtPlansController < HouseholdController
      def show
        strategy = params[:strategy].presence
        if strategy && !Debts::Plan::STRATEGIES.include?(strategy)
          raise Api::BadRequest, "strategy must be one of #{Debts::Plan::STRATEGIES.join(", ")}."
        end
        render_data(serializer.debt_plan(Debts::Overview.new(household, viewer: Current.user, strategy: strategy,
          extra_cents: extra_param)))
      end

      def update
        Debts::SavePreferences.call(household: household, strategy: params[:strategy], extra_cents: extra_param)
        render_data(serializer.debt_plan(Debts::Overview.new(household.reload, viewer: Current.user)))
      end

      private
        def extra_param
          cents = cents_param(:extra)
          raise Api::BadRequest, "extra must be zero or more." if cents&.negative?
          cents && [ cents, DebtPlan::MAX_EXTRA_CENTS ].min
        end
    end
  end
end
