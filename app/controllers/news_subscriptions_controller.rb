# Settings toggle for Dura news (product announcement emails). A user setting,
# so it works from a pocket as well.
class NewsSubscriptionsController < ApplicationController
  def update
    if ActiveModel::Type::Boolean.new.cast(params[:subscribed])
      Current.user.subscribe_to_news!
      notice = "Dura news is on."
    else
      Current.user.unsubscribe_from_news!
      notice = "Dura news is off."
    end
    redirect_to settings_path(anchor: "dura-news"), notice: notice, status: :see_other
  end
end
