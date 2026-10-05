# Tenancy (PRD §4.2). Current.household comes from the session and is checked
# against the signed-in user's memberships on every request. Controllers load
# tenant records only through Current.household associations.
module HouseholdScoped
  extend ActiveSupport::Concern

  included do
    before_action :set_current_household
    helper_method :current_household, :current_membership
  end

  class_methods do
    def skip_household(**options)
      skip_before_action :set_current_household, **options
    end
  end

  private
    def current_household = Current.household
    def current_membership = Current.membership

    def set_current_household
      return unless authenticated?
      memberships = Current.user.memberships.includes(:household).to_a
      membership = memberships.find { |m| m.household_id == session[:household_id] } ||
        memberships.reject { |m| m.household.demo? }.min_by(&:id) || memberships.min_by(&:id)

      if membership
        session[:household_id] = membership.household_id
        Current.membership = membership
        Current.household = membership.household
      else
        session.delete(:household_id)
        redirect_to new_household_path
      end
    end

    def require_owner!
      head :forbidden unless Current.membership&.owner?
    end

    def switch_household!(household)
      session[:household_id] = household.id
    end
end
