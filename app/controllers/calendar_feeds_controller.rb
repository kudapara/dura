# The private calendar feed and its Settings controls.
#
# feed is public: the signed token in the URL is the whole credential, so no
# sign-in, no consent check and no household. Everything else is the signed-in
# member of the current household.
class CalendarFeedsController < ApplicationController
  allow_unauthenticated_access only: :feed
  skip_household only: :feed
  skip_consent_check only: :feed

  def feed
    membership = Membership.find_by_calendar_feed_token(params[:token].to_s)
    # A withdrawn agreement disables the account at once, and the membership
    # outlives it until the closure job runs: refuse the link in that window.
    return head :not_found unless membership&.calendar_feed_active?
    return head :not_found if membership.user.disabled?

    response.headers["Cache-Control"] = "private, no-store"
    render plain: Calendars::Feed.new(membership).to_ics, content_type: "text/calendar; charset=utf-8"
  end

  # show_amounts, and scope (mine | all: only the bills this member pays).
  def update
    if params.key?(:scope)
      current_membership.update!(calendar_scope: Membership::SCOPES.include?(params[:scope]) ? params[:scope] : "all")
      return redirect_to settings_path(anchor: "calendar-feed"), status: :see_other,
        notice: current_membership.calendar_scope == "mine" ? "The calendar feed now has only your bills." : "The calendar feed has every bill again."
    end
    current_membership.update!(calendar_show_amounts: ActiveModel::Type::Boolean.new.cast(params[:show_amounts]))
    redirect_to settings_path(anchor: "calendar-feed"), status: :see_other,
      notice: current_membership.calendar_show_amounts ? "Amounts are now in the calendar feed." : "Amounts are out of the calendar feed."
  end

  def rotate
    current_membership.regenerate_calendar_feed_token!
    redirect_to settings_path(anchor: "calendar-feed"), status: :see_other,
      notice: "New calendar URL. The old one stopped working."
  end

  def revoke
    current_membership.revoke_calendar_feed!
    redirect_to settings_path(anchor: "calendar-feed"), status: :see_other,
      notice: "Calendar feed stopped. Every old URL is dead."
  end
end
