# "Paying off debt": the plan for getting out of debt, from the debts owed
# outside Dura and the Dura loans the household or you owe (Debts::Overview).
# The simulation is Debts::Plan; this only reads params and remembers the
# household's strategy and extra (Debts::SavePreferences). Nothing here moves
# money.
class DebtPlansController < ApplicationController
  rescue_from Ledger::Error do |error|
    redirect_to debt_plan_path, alert: error.message, status: :see_other
  end

  def show
    @overview = Debts::Overview.new(Current.household, viewer: Current.user)
  end

  # The strategy toggle and the extra slider. Saved for the household, then
  # the headline and the order re-render in place (Turbo Stream) or the page reloads (no JS).
  def update
    extra = params[:extra].nil? ? nil : Money.parse(params[:extra].to_s.presence || "0")
    raise Ledger::Error, "The extra each month must be an amount, like 50." if params[:extra].present? && extra.nil?
    Debts::SavePreferences.call(household: Current.household, strategy: params[:strategy], extra_cents: extra&.clamp(0, nil))
    @overview = Debts::Overview.new(Current.household, viewer: Current.user)
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: [
          turbo_stream.replace("debt-plan-headline", partial: "debt_plans/headline", locals: { overview: @overview }),
          turbo_stream.replace("debt-plan-strategies", partial: "debt_plans/strategies", locals: { overview: @overview }),
          turbo_stream.replace("debt-plan-order", partial: "debt_plans/order", locals: { overview: @overview })
        ]
      end
      format.html { redirect_to debt_plan_path, status: :see_other }
    end
  end
end
