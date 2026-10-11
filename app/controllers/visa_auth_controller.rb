# Sign in with Muchiround Visa (Logto, OIDC authorization-code flow + PKCE).
# Dual-run: password, magic link, invitations and API/CLI tokens still work.
#
#   POST   /auth/visa           start: off to Visa (signed-out)
#   POST   /auth/visa/link      "Link your Visa" from Settings (signed-in)
#   GET    /auth/visa/callback  Visa sends people back here
#   DELETE /auth/visa/session   sign out of Dura and of Visa (RP-initiated logout)
class VisaAuthController < ApplicationController
  allow_unauthenticated_access only: %i[start callback destroy]
  skip_household
  before_action :require_visa, only: %i[start link callback]
  rate_limit to: 20, within: 1.minute, only: %i[start link callback],
    with: -> { redirect_to new_session_path, alert: "Too many attempts. Wait a minute and try again." }

  def start
    session.delete(:visa_link_user_id)
    session[:visa_return_to] = safe_path(params[:return_to]) || local_path(session[:return_to_after_authenticating])
    visa.sign_in(redirect_uri: Visa.callback_url(request))
  end

  def link
    session[:visa_link_user_id] = Current.user.id
    visa.sign_in(redirect_uri: Visa.callback_url(request))
  end

  def callback
    visa.handle_sign_in_callback(url: request.original_url)
    claims = visa.id_token_claims.to_h
    link_user_id, return_to, household_id = %i[visa_link_user_id visa_return_to household_id].map { |key| session[key] }

    # New session id after authenticating; also drops Visa's PKCE/state data.
    reset_session
    link_user_id ? finish_link(link_user_id, claims, household_id) : finish_sign_in(claims, return_to)
  rescue Visa::Refused => e
    redirect_to(link_user_id && authenticated? ? settings_path : new_session_path, alert: e.message)
  rescue StandardError => e
    Rails.logger.warn("Visa callback failed: #{e.class}: #{e.message.truncate(200)}")
    redirect_to new_session_path, alert: "We couldn't sign you in with Visa. Please try again."
  end

  def destroy
    if authenticated?
      terminate_session
    else
      reset_session
    end
    target = Visa.configured? ? Visa.sign_out_url(new_session_url) : new_session_path
    redirect_to target, allow_other_host: true, status: :see_other
  end

  private
    def finish_sign_in(claims, return_to)
      result = Visa::Resolve.call(claims)
      if authenticated? && Current.user != result.user
        Current.session.destroy
        Current.session = nil
      end
      start_new_session_for(result.user) unless Current.user == result.user
      session[:signed_in_with_visa] = true

      notice = result.outcome == :linked ? "Your Dura account is now linked to your Visa." : nil
      default = result.created? ? new_household_path : root_path
      redirect_to return_to || default, notice: notice
    end

    def finish_link(link_user_id, claims, household_id)
      user = Current.user if authenticated?
      return redirect_to(new_session_path, alert: "Sign in to Dura first, then link your Visa.") unless user&.id == link_user_id

      Visa::Link.call(user: user, claims: claims)
      session[:household_id] = household_id if household_id
      redirect_to settings_path, notice: "Your Visa is linked. Next time, sign in with Muchiround Visa."
    end

    def require_visa
      redirect_to new_session_path, alert: "Visa sign-in isn't switched on yet." unless Visa.configured?
    end

    def visa
      @visa ||= Visa.client(session: session, navigate: ->(uri) { redirect_to(uri, allow_other_host: true) if uri })
    end

    def safe_path(path)
      path if path.is_a?(String) && path.start_with?("/") && !path.start_with?("//") && !path.include?("\\")
    end

    # request_authentication stores the full URL; keep it only if it's ours.
    def local_path(url)
      uri = URI.parse(url.to_s)
      safe_path(uri.request_uri) if uri.host == request.host
    rescue URI::InvalidURIError
      nil
    end
end
