# Investments on the web: things the household pays into and keeps (a stand,
# a car, shares). The list, one investment with its payments, add, edit,
# archive, reopen. An investment loads only through Current.household, so
# another household's id is a 404. Payments are Investments::PaymentsController.
class InvestmentsController < ApplicationController
  before_action :set_investment, only: %i[show edit update archive reopen]

  def index
    investments = Current.household.investments.ordered.includes(:household).to_a
    @active, @archived = investments.partition(&:active?)
    @summaries = investments.index_with(&:summary)
  end

  def show
    @summary = @investment.summary
  end

  def new
    @investment = Current.household.investments.new
    prepare_form
  end

  def create
    @investment = Current.household.investments.new(investment_params)
    @investment.created_by = Current.user
    if @investment.save
      redirect_to investment_path(@investment), notice: "Added #{@investment.name}. Record a payment when you make one.", status: :see_other
    else
      prepare_form
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    prepare_form
  end

  def update
    if @investment.update(investment_params)
      redirect_to investment_path(@investment), notice: "Saved.", status: :see_other
    else
      prepare_form
      render :edit, status: :unprocessable_entity
    end
  end

  def archive
    @investment.update!(status: "archived", closed_at: Time.current)
    redirect_to investments_path, notice: "#{@investment.name} archived. Its payments stay in the history.", status: :see_other
  end

  def reopen
    @investment.update!(status: "active", closed_at: nil)
    redirect_to investment_path(@investment), notice: "Reopened.", status: :see_other
  end

  private
    def set_investment
      @investment = Current.household.investments.find(params[:id])
    end

    def investment_params
      params.require(:investment).permit(:name, :payee, :price, :monthly_payment, :paid_before, :target_on, :envelope_id, :note)
    end

    def prepare_form
      @snapshot = Ledger::Snapshot.new(Current.household)
      @envelopes = @snapshot.spendable
    end
end
