# Settings toggle for the weekly digest email. A user setting: it covers all
# of the user's households, so it works from a pocket as well.
class DigestSubscriptionsController < ApplicationController
  include SettingsResponder

  def update
    if ActiveModel::Type::Boolean.new.cast(params[:subscribed])
      Current.user.subscribe_to_digest!
      notice = "Weekly email is on."
    else
      Current.user.unsubscribe_from_digest!
      notice = "Weekly email is off."
    end
    respond_setting "notifications", "weekly-email", notice
  end
end
