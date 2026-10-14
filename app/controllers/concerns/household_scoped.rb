# Tenancy (PRD §4.2). Current.household comes from the session and is checked
# against the signed-in user's memberships on every request. Controllers load
# tenant records only through Current.household associations.
#
# Private pockets (Household#pocket?) are households too, but never the
# landing table: without an explicit choice the user lands on a shared real
# household, then a shared sample one, and on their pocket only when they have
# nothing else. An open pocket closes after POCKET_IDLE without a request, so
# the next day starts on the household again.
module HouseholdScoped
  extend ActiveSupport::Concern

  POCKET_IDLE = 12.hours

  included do
    before_action :set_current_household
    helper_method :current_household, :current_membership, :shared_household_for_return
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
      membership = memberships.find { |m| m.household_id == session[:household_id] }
      membership = nil if membership&.household&.pocket? && pocket_idle?
      membership ||= landing_membership(memberships)

      if membership
        switch_household!(membership.household)
        Current.membership = membership
        Current.household = membership.household
      else
        session.delete(:household_id)
        redirect_to new_household_path
      end
    end

    def landing_membership(memberships)
      shared, pockets = memberships.partition { |m| !m.household.pocket? }
      shared.reject { |m| m.household.demo? }.min_by(&:id) || shared.min_by(&:id) || pockets.min_by(&:id)
    end

    def pocket_idle?
      session[:pocket_seen_at].to_i < POCKET_IDLE.ago.to_i
    end

    def require_owner!
      head :forbidden unless Current.membership&.owner?
    end

    # Invitations, join codes and member management don't exist in a pocket.
    def forbid_in_pocket!
      raise ActiveRecord::RecordNotFound if Current.household&.pocket?
    end

    def switch_household!(household)
      session[:household_id] = household.id
      if household.pocket?
        session[:pocket_seen_at] = Time.current.to_i
      else
        session[:shared_household_id] = household.id
      end
    end

    # "Back to <household>" from inside the pocket: the shared household the
    # user came from, or their usual landing table.
    def shared_household_for_return
      memberships = Current.user.memberships.includes(:household).reject { |m| m.household.pocket? }
      (memberships.find { |m| m.household_id == session[:shared_household_id] } || landing_membership(memberships))&.household
    end
end
