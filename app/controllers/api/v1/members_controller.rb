module Api
  module V1
    class MembersController < HouseholdController
      def index
        render_data(household.memberships.includes(:user).order(:id).map { |m| serializer.member(m) })
      end
    end
  end
end
