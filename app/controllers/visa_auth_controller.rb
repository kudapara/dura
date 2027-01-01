# Sign in with Muchiround ID (Logto, OIDC authorization-code flow + PKCE).
# Dual-run: password, magic link, invitations and API/CLI tokens still work.
#
#   POST   /auth/visa           start: off to Visa (signed-out)
#   POST   /auth/visa/link      "Link your Visa" from Settings (signed-in)
#   GET    /auth/visa/callback  Visa sends people back here
#   GET    /auth/visa/confirm   link notice for an existing Dura account
#   POST   /auth/visa/confirm     "Link my account"
#   DELETE /auth/visa/confirm     "Not now"
#   GET    /auth/visa/welcome   link notice for someone new, before Dura makes them an account
#   POST   /auth/visa/welcome     "Link my account"
#   DELETE /auth/visa/welcome     "Not now"
#   DELETE /auth/visa/session   sign out of Dura and of Visa (RP-initiated logout)
#
# Nothing attaches a Visa account to a Dura account silently (Legal L2): the
# callback only stores an offer in the session (30 minutes), and Visa::Link
# writes after the person presses "Link my account". "Not now" leaves the
# Dura account exactly as it was.
class VisaAuthController < ApplicationController
  PENDING_TTL = 30.minutes
  EXPIRED = "That took too long. Start again with Muchiround ID.".freeze

  allow_unauthenticated_access only: %i[start callback destroy confirm accept_link decline_link welcome accept_welcome decline_welcome]
  skip_household
  skip_consent_check
  before_action :require_visa, only: %i[start link callback accept_link accept_welcome]
  rate_limit to: 20, within: 1.minute, only: %i[start link callback accept_link accept_welcome],
    with: -> { redirect_to new_session_path, alert: "Too many attempts. Wait a minute and try again." }

  def start
    session.delete(:visa_link_user_id)
    session[:visa_return_to] = safe_path(params[:return_to]) || local_path(session[:return_to_after_authenticating])
    visa.sign_in(redirect_uri: Visa.callback_url(request), extra_params: Visa.sign_in_params)
  end

  def link
    session[:visa_link_user_id] = Current.user.id
    visa.sign_in(redirect_uri: Visa.callback_url(request), extra_params: Visa.sign_in_params)
  end

  def callback
    visa.handle_sign_in_callback(url: request.original_url)
    claims = visa.id_token_claims.to_h
    link_user_id, return_to, household_id = %i[visa_link_user_id visa_return_to household_id].map { |key| session[key] }

    # New session id after authenticating; also drops Visa's PKCE/state data.
    reset_session
    link_user_id ? finish_link(link_user_id, claims, household_id) : finish_sign_in(claims, return_to)
  rescue Visa::Refused => e
    redirect_to(link_user_id && authenticated? ? account_path : new_session_path, alert: e.message)
  rescue StandardError => e
    Rails.logger.warn("Visa callback failed: #{e.class}: #{e.message.truncate(200)}")
    redirect_to new_session_path, alert: "We couldn't sign you in with Muchiround ID. Please try again."
  end

  # The link notice for an existing Dura account (verified-email match, or Settings).
  def confirm
    @link = pending(:visa_link) or return redirect_to(new_session_path, alert: EXPIRED)
    @user = User.find_by(id: @link["user_id"]) or return redirect_to(new_session_path)
    if @link["mode"] == "settings" && (!authenticated? || Current.user != @user)
      redirect_to new_session_path, alert: "Sign in to Dura first, then link your Muchiround ID."
    end
  end

  def accept_link
    link = pending(:visa_link) or return redirect_to(new_session_path, alert: EXPIRED)
    session.delete(:visa_link)
    link["mode"] == "settings" ? accept_settings_link(link) : accept_sign_in_link(link)
  rescue Visa::Refused => e
    redirect_to(link["mode"] == "settings" && authenticated? ? account_path : new_session_path, alert: e.message)
  end

  def decline_link
    link = session.delete(:visa_link)
    if link.is_a?(Hash) && link["mode"] == "settings" && authenticated?
      redirect_to account_path, notice: "Not linked. Nothing changed."
    else
      redirect_to new_session_path, notice: "Not linked. You can still sign in with your email."
    end
  end

  # A Visa account with no Dura account yet: the link notice, then Dura's own
  # sign-up (create or join a household).
  def welcome
    @pending = pending(:visa_pending) or return redirect_to(new_session_path, alert: EXPIRED)
  end

  def accept_welcome
    pending = pending(:visa_pending) or return redirect_to(new_session_path, alert: EXPIRED)
    session.delete(:visa_pending)
    user = Visa::Link.sign_up(sub: pending["sub"], email: pending["email"], first_name: pending["first_name"])
    sign_in_with_visa(user)
    redirect_to pending["return_to"] || new_household_path
  rescue Visa::Refused => e
    redirect_to new_session_path, alert: e.message
  end

  def decline_welcome
    session.delete(:visa_pending)
    redirect_to new_session_path, notice: "Not linked. Nothing from Muchiround ID was kept."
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
      case result.outcome
      when :signed_in
        sign_in_with_visa(result.user)
        redirect_to return_to || root_path
      when :link_offer
        session[:visa_link] = { "mode" => "sign_in", "sub" => result.sub, "email" => result.email,
                                "user_id" => result.user.id, "return_to" => return_to, "at" => Time.current.to_i }.compact
        redirect_to visa_confirm_path
      else
        session[:visa_pending] = { "sub" => result.sub, "email" => result.email, "first_name" => result.first_name,
                                   "return_to" => return_to, "at" => Time.current.to_i }.compact
        redirect_to visa_welcome_path
      end
    end

    def finish_link(link_user_id, claims, household_id)
      user = Current.user if authenticated?
      return redirect_to(new_session_path, alert: "Sign in to Dura first, then link your Muchiround ID.") unless user&.id == link_user_id

      session[:household_id] = household_id if household_id
      sub = claims.with_indifferent_access[:sub].to_s.strip
      if (reason = Visa::Link.refusal(user, sub))
        return redirect_to(account_path, alert: reason)
      end
      return redirect_to(account_path, notice: "This Muchiround ID is already linked.") if user.visa_sub == sub

      session[:visa_link] = { "mode" => "settings", "sub" => sub, "user_id" => user.id, "at" => Time.current.to_i }
      redirect_to visa_confirm_path
    end

    # Settings: only the Dura session that asked can accept.
    def accept_settings_link(link)
      user = Current.user if authenticated?
      return redirect_to(new_session_path, alert: "Sign in to Dura first, then link your Muchiround ID.") unless user&.id == link["user_id"]

      Visa::Link.call(user: user, sub: link["sub"])
      redirect_to account_path, notice: "Your Muchiround ID is linked. Next time, sign in with Muchiround ID."
    end

    # They proved the email to Visa and pressed "Link my account": link, then sign in.
    def accept_sign_in_link(link)
      user = User.find_by(id: link["user_id"]) or return redirect_to(new_session_path, alert: EXPIRED)
      Visa::Link.confirm_email(user: user, sub: link["sub"], email: link["email"])
      sign_in_with_visa(user)
      redirect_to link["return_to"] || root_path, notice: "Your Dura account is now linked to your Muchiround ID."
    end

    def sign_in_with_visa(user)
      if authenticated? && Current.user != user
        Current.session.destroy
        Current.session = nil
      end
      start_new_session_for(user) unless Current.user == user
      session[:signed_in_with_visa] = true
    end

    # An offer from the callback, or nil once it is missing or older than PENDING_TTL.
    def pending(key)
      offer = session[key]
      return nil unless offer.is_a?(Hash) && offer["sub"].present?
      if offer["at"].to_i < PENDING_TTL.ago.to_i
        session.delete(key)
        return nil
      end
      offer
    end

    def require_visa
      redirect_to new_session_path, alert: "Muchiround ID sign-in isn't switched on yet." unless Visa.configured?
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
