# The inbox: every line Dura has told the signed-in person, across all their
# households. Things still waiting on them sit on top; opening the page marks
# the rest read.
#
# A person who only belongs to a savings group has no household, and still
# has an inbox: the household is loaded when there is one and not required.
class NotificationsController < ApplicationController
  skip_household
  before_action -> { set_current_household if Current.user.memberships.exists? }

  def index
    rows = Current.user.notifications.known.newest_first.limit(100).includes(:subject, :actor, :household).select(&:visible?)
    @unread_ids = rows.select(&:unread?).map(&:id).to_set
    @needs_you, @earlier = rows.partition(&:needs_you?)
    @several_places = rows.filter_map(&:place).uniq.size > 1
    Current.user.notifications.unread.where(id: rows.map(&:id)).update_all(read_at: Time.current)
  end

  # A page had this on screen while the person was looking: no push needed.
  def seen
    Current.user.notifications.where(id: params[:id]).update_all(seen_at: Time.current)
    head :no_content
  end

  # From the inbox, a toast or a push. The paths a notification points at are
  # household pages, so the session moves to its household first.
  def open
    notification = Current.user.notifications.known.find_by(id: params[:id])
    return redirect_to notifications_path, status: :see_other unless notification&.visible?

    now = Time.current
    notification.update_columns(read_at: notification.read_at || now, seen_at: now,
      opened_at: notification.opened_at || (now if params[:from] == "push"))
    household = notification.household
    if household && household.id != Current.household&.id && Current.user.memberships.exists?(household_id: household.id)
      switch_household!(household)
    end
    redirect_to notification.path, status: :see_other
  end
end
