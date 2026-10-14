# The signed-in user's private pocket: a solo book only they can see. The
# first visit creates it (copying currency and month from the current
# household); every visit switches to it. Nobody else can reach it: it is
# looked up through Current.user, never through an id in the URL.
class PocketsController < ApplicationController
  def show
    pocket = Current.household.pocket? ? Current.household : Users::Pocket.find_or_create_for(Current.user, like: Current.household)
    switch_household!(pocket)
    redirect_to root_path
  end
end
