module Api
  module V1
    class MembersController < HouseholdController
      # A private pocket has no members to manage: 404, like the web app.
      before_action -> { raise ActiveRecord::RecordNotFound if household.pocket? }

      def index
        render_data(household.memberships.includes(:user).order(:id).map { |m| serializer.member(m) })
      end
    end
  end
end
