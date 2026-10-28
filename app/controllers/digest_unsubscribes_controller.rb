# One-click unsubscribe from the weekly digest email. No sign-in: the signed
# token in the link names the user. GET shows a confirm page (link scanners
# prefetch GETs, so it changes nothing); POST unsubscribes. The POST also takes
# RFC 8058 one-click requests that mail providers send from the
# List-Unsubscribe-Post header, which carry no CSRF token.
#
# Every response is the same for a bad token and never shows an email address,
# so the page can't be used to learn whether someone has an account.
class DigestUnsubscribesController < ApplicationController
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

    @user.unsubscribe_from_digest!
    render :done
  end

  private
    def find_user
      User.find_by_token_for(:digest_unsubscribe, params[:token].to_s)
    end
end
