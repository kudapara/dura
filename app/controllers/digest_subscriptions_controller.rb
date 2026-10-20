# Settings toggle for the weekly digest email. A user setting: it covers all
# of the user's households, so it works from a pocket as well.
class DigestSubscriptionsController < ApplicationController
  def update
    if ActiveModel::Type::Boolean.new.cast(params[:subscribed])
      Current.user.subscribe_to_digest!
      notice = "Weekly email is on."
    else
      Current.user.unsubscribe_from_digest!
      notice = "Weekly email is off."
    end
    redirect_to settings_path(anchor: "weekly-email"), notice: notice, status: :see_other
  end
end
