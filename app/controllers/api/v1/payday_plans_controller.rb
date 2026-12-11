module Api
  module V1
    # The suggested payday split for an amount of cash. Read-only: it suggests,
    # the cash-in is what records anything. Plain Ruby arithmetic
    # (Planning::Payday), never the AI.
    class PaydayPlansController < HouseholdController
      def show
        cash = cents_param(:cash)
        raise Api::BadRequest, "cash must be an amount like 120.50." unless cash.is_a?(Integer) && cash.positive?

        plan = Planning::Payday.new(household, cash_cents: cash).call
        render_data(serializer.payday(plan))
      end
    end
  end
end
