module Api
  module V1
    class HouseholdsController < BaseController
      def index
        s = Api::Serializer.new
        memberships = Current.user.memberships.includes(:household).order(:id)
        render_data(memberships.map { |m| s.household_brief(m) })
      end

      # The table: balances, budgets, IOUs and totals for this month.
      def show
        membership = Current.user.memberships.includes(:household).find_by!(household_id: params[:id])
        render_data(Api::Serializer.new(membership.household).table(membership))
      end
    end
  end
end
