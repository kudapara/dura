# Settings toggle for Dura news (product announcement emails). A user setting,
# so it works from a pocket as well.
class NewsSubscriptionsController < ApplicationController
  include SettingsResponder

  def update
    if ActiveModel::Type::Boolean.new.cast(params[:subscribed])
      Current.user.subscribe_to_news!
      notice = "Dura news is on."
    else
      Current.user.unsubscribe_from_news!
      notice = "Dura news is off."
    end
    respond_setting "notifications", "dura-news", notice
  end
end
