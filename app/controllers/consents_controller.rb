# Written consent (Legal 5.1 to 5.4, 5.6 Q-1/Q-2).
#
#   GET    /consent             the consent screen (core 5.1 + optional AI 5.2)
#   POST   /consent             "Agree and continue": core required, AI optional
#   GET    /consent/copy        download a copy (Visa users with no real address)
#   PATCH  /consent/ai          the AI switch in Settings: enabled=0 turns it off;
#                               enabled=1 needs the ticked 5.2 box (ai=1)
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
    return redirect_to(after_consent_path) if Current.user.reachable_by_email?

    # 5.3: no email for Visa placeholder addresses, so the copy is shown here
    # (recorded as copy_via "screen") with a download link, then they go on.
    @text = Consent.text
    @kinds = kinds
    @continue_path = after_consent_path
    render :agreed
  end

  def edit
    @text = Consent.text
    @core = Consent.latest_for(Current.user, :core)
    @ai_on = Current.user.ai_consent?
    # What this person actually agreed to: the text of the version on their
    # own rows (a -28b grant stays -28b; Legal 4.13 C), not today's text.
    @agreed_text = Consent.text(@core.version)
    @agreed_ai_text = Consent.text(Consent.latest_for(Current.user, :ai).version) if @ai_on
    @ai_households = ai_households
    @households = Current.user.households.real.includes(:users).order(:id)
    @blockers = Users::Closure.ownership_blockers(Current.user)
  end

  def ai
    if params[:enabled] == "1" && params[:ai] != "1"
      redirect_to agreement_path, alert: "Tick the box to turn AI on.", status: :see_other
      return
    elsif params[:enabled] == "1"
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
    ai_grant = Consent.latest_for(Current.user, :ai) if Current.user.ai_consent?
    kinds = [ "core", ("ai" if ai_grant) ].compact
    body = render_to_string(partial: "consents/copy", formats: :text,
      locals: { user: Current.user, kinds: kinds, agreed_at: grant.granted_at, version: grant.version, ai_version: ai_grant&.version })
    send_data body, filename: "dura-agreement-#{grant.version}.txt", type: "text/plain", disposition: "attachment"
  end

  # Withdrawing the core agreement closes the account (5.4), so it is the same
  # request as Settings > "Close my account" (Users::Closure.request!).
  def destroy
    Users::Closure.request!(Current.user, ip: request.remote_ip, user_agent: request.user_agent)
    cookies.delete(:session_id)
    reset_session
    redirect_to new_session_path, status: :see_other,
      notice: "You withdrew your agreement. Your account is closed to sign-in and will be deleted within 30 days."
  rescue Users::Closure::OwnerMustTransfer => e
    redirect_to agreement_path, alert: e.message, status: :see_other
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
