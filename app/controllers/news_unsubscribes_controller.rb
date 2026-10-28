# One-click "Don't send me Dura news" from a product announcement email
# (Legal E-8). Same shape as DigestUnsubscribesController: no sign-in, the
# signed token in the link names the user; GET shows a confirm page that
# changes nothing (link scanners prefetch GETs); POST opts out, and also takes
# RFC 8058 one-click requests sent from the List-Unsubscribe-Post header, which
# carry no CSRF token. A bad token gets the same page every time and never
# shows an email address.
class NewsUnsubscribesController < ApplicationController
  allow_unauthenticated_access
  skip_household
  skip_consent_check
  skip_forgery_protection only: :create

  def show
    @token = params[:token].to_s
    @user = find_user
    render status: (@user ? :ok : :not_found)
  end

  def create
    @user = find_user
    return render(:show, status: :not_found) unless @user

    @user.unsubscribe_from_news!
    render :done
  end

  private
    def find_user
      User.find_by_token_for(:news_unsubscribe, params[:token].to_s)
    end
end
