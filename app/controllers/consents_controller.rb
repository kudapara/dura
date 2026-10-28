# Written consent (Legal 5.1 to 5.4). Backend and bare views from slice 1;
# the consent screen and Settings "Your agreement" get their real design in
# slice 2.
#
#   GET    /consent             the consent screen (core 5.1 + optional AI 5.2)
#   POST   /consent             "Agree and continue": core required, AI optional
#   GET    /consent/copy        download a copy (Visa users with no real address)
#   PATCH  /consent/ai          the AI switch in Settings (enabled=1 or 0)
#   DELETE /consent             withdraw the core consent: account disabled, signed out
#   GET    /settings/agreement  Settings > "Your agreement" (the emailed copy links here)
class ConsentsController < ApplicationController
  skip_consent_check
  skip_household
  before_action :require_consent_given, only: %i[edit ai copy destroy]

  def show
    return redirect_to(after_consent_path) if consent_given?
    @text = Consent.text
    @ai_households = ai_households
  end

  def create
    return redirect_to(after_consent_path) if consent_given? && params[:ai] != "1"
    unless params[:core] == "1"
      return redirect_to(consent_path, alert: "Tick the box to agree, or choose Not now.")
    end

    kinds = [ "core", ("ai" if params[:ai] == "1") ].compact
    Consents::Grant.call(user: Current.user, kinds: kinds, ip: request.remote_ip, user_agent: request.user_agent)
    redirect_to after_consent_path
  end

  def edit
    @text = Consent.text
    @core = Consent.latest_for(Current.user, :core)
    @ai_on = Current.user.ai_consent?
    @ai_households = ai_households
  end

  def ai
    if params[:enabled] == "1"
      Consents::Grant.call(user: Current.user, kinds: %w[ai], ip: request.remote_ip, user_agent: request.user_agent)
      notice = "AI is on for you."
    else
      Consents::Withdraw.call(user: Current.user, kind: :ai, ip: request.remote_ip, user_agent: request.user_agent)
      notice = "AI is off for you."
    end
    redirect_to agreement_path, notice: notice, status: :see_other
  end

  def copy
    grant = Consent.latest_for(Current.user, :core)
    kinds = [ "core", ("ai" if Current.user.ai_consent?) ].compact
    body = render_to_string(partial: "consents/copy", formats: :text,
      locals: { user: Current.user, kinds: kinds, agreed_at: grant.granted_at, version: grant.version })
    send_data body, filename: "dura-agreement-#{grant.version}.txt", type: "text/plain", disposition: "attachment"
  end

  def destroy
    Consents::Withdraw.call(user: Current.user, kind: :core, ip: request.remote_ip, user_agent: request.user_agent)
    cookies.delete(:session_id)
    reset_session
    redirect_to new_session_path, status: :see_other,
      notice: "You withdrew your agreement. Your account is closed to sign-in and will be deleted within 30 days."
  end

  private
    def require_consent_given
      redirect_to consent_path unless consent_given?
    end

    # Households of this person where someone else's consent already has AI on
    # (5.2 "AI is already on in ..."; Q-2), as [household, first names].
    def ai_households
      Current.user.households.includes(:users).filter_map do |household|
        names = AiGate.consenting_members(household).where.not(id: Current.user.id).map(&:display_name)
        [ household, names ] if names.any? && !household.pocket?
      end
    end
end
