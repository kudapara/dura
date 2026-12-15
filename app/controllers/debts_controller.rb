# Debts owed outside Dura on the web: add, see the history, edit details,
# mark paid off or archive, reopen. Every change goes through Debts::*; a
# debt is a record of what was agreed and never moves money. Debts load only
# through Current.household, so another household's id is a 404.
class DebtsController < ApplicationController
  before_action :set_debt, only: %i[show edit update close reopen]
  rescue_from Ledger::Error do |error|
    redirect_to @debt ? debt_path(@debt) : debt_plan_path, alert: error.message, status: :see_other
  end

  def show
    @events = @debt.events.includes(:actor, :household, :entry).reverse
  end

  def new
    @debt = Current.household.debts.new(kind: "credit_card")
  end

  def create
    @debt = Debts::Add.call(household: Current.household, user: Current.user, attributes: debt_params)
    redirect_to debt_plan_path, notice: "Added #{@debt.name}. It's a record for the plan; nothing moved.", status: :see_other
  rescue ActiveRecord::RecordInvalid => e
    @debt = e.record
    render :new, status: :unprocessable_entity
  end

  def edit; end

  def update
    Debts::Edit.call(debt: @debt, user: Current.user, attributes: debt_params.except(:balance))
    redirect_to debt_path(@debt), notice: "Saved.", status: :see_other
  rescue ActiveRecord::RecordInvalid
    render :edit, status: :unprocessable_entity
  end

  def close
    Debts::Close.call(debt: @debt, user: Current.user, as: params[:as])
    notice = @debt.paid_off? ? "#{@debt.name} is paid off. Well done." : "#{@debt.name} archived. Its history stays."
    redirect_to debt_plan_path, notice: notice, status: :see_other
  end

  def reopen
    Debts::Reopen.call(debt: @debt, user: Current.user)
    redirect_to debt_path(@debt), notice: "Reopened. It's back in the plan.", status: :see_other
  end

  private
    def set_debt
      @debt = Current.household.debts.find(params[:id])
    end

    def debt_params
      params.require(:debt).permit(:name, :kind, :lender, :balance, :rate, :minimum_payment, :due_day, :note)
    end
end
