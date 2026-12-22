# Settings > "Close my account" (Legal E-6; Privacy Notice sections 3 and 8;
# Terms 10.1). Export first, then one confirm tick. It ends exactly like
# withdrawing the core agreement (Users::Closure.request!): signed out now,
# the account closed by CloseAccountsJob within 30 days.
#
#   GET  /account/close   what happens, the exports, any household to hand over
#   POST /account/close   confirm=1 required; refused while an owner still
#                         has to hand a shared household over
class AccountClosuresController < ApplicationController
  skip_household

  def show
    @households = Current.user.households.real.order(:id)
    @blockers = Users::Closure.ownership_blockers(Current.user)
    @deleting = Users::Closure.sole_member_households(Current.user)
    # M12: a keeper hands each group with other members over first.
    @keeping = Mukando::Closure.keeper_blockers(Current.user)
  end

  def create
    unless params[:confirm] == "1"
      return redirect_to(account_closure_path, alert: "Tick the box to confirm.", status: :see_other)
    end
    Users::Closure.request!(Current.user, ip: request.remote_ip, user_agent: request.user_agent)
    SecurityMailer.closure_requested(Current.user).deliver_later
    cookies.delete(:session_id)
    reset_session
    redirect_to new_session_path, status: :see_other,
      notice: "Your account is closed to sign-in and will be deleted within 30 days."
  rescue Users::Closure::OwnerMustTransfer => e
    redirect_to account_closure_path, alert: e.message, status: :see_other
  end
end
