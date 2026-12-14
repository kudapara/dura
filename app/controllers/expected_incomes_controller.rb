# Expected income on the web: money the household knows is coming, with the
# dates it should arrive. Like bills it is a plan: nothing moves until the
# cash-in is recorded, and linking a cash-in to a date is what marks it
# received (ExpectedIncomes::Match). Everything loads through
# Current.household, so another household's id is a 404.
class ExpectedIncomesController < ApplicationController
  before_action :set_income, only: %i[show edit update archive]

  def index
    @plan = Planning::Month.new(Current.household).prepare!
    @incomes = Current.household.expected_incomes.active.includes(:funding_source).ordered
  end

  def show
    today = Current.household.today
    ExpectedIncomes::Occurrences.ensure_for(Current.household, from: [ @income.expected_on, today - 1.month ].min,
      to: [ @income.expected_on, today + 60 ].max)
    # Received dates stay as history; open ones only around now, so the page
    # doesn't list a year of identical rows.
    @occurrences = @income.occurrences.includes(:household, :received_entry).ordered
      .select { |o| o.received? || o.expected_on >= today - 1.month }
    @cash_ins = recent_cash_ins
  end

  def new
    @income = Current.household.expected_incomes.new(expected_on: Current.household.today, repeat: "monthly")
    prepare_form
  end

  def create
    @income = Current.household.expected_incomes.new(income_params)
    @income.created_by = Current.user
    if @income.save
      ExpectedIncomes::Occurrences.ensure_for(Current.household, from: @income.expected_on,
        to: Current.household.month_range.end.to_date + 1.month)
      redirect_to expected_incomes_path, notice: "Added #{@income.name}. Nothing moves until the money arrives.", status: :see_other
    else
      prepare_form
      render :new, status: :unprocessable_entity
    end
  end

  def edit = prepare_form

  def update
    if @income.update(income_params)
      redirect_to expected_income_path(@income), notice: "Saved. Future dates follow the change.", status: :see_other
    else
      prepare_form
      render :edit, status: :unprocessable_entity
    end
  end

  # Archive, never delete: received dates keep pointing at their cash-ins.
  def archive
    @income.update!(archived_at: Time.current)
    redirect_to expected_incomes_path, notice: "#{@income.name} archived. Its history stays.", status: :see_other
  end

  private
    def set_income
      @income = Current.household.expected_incomes.find(params[:id])
    end

    def income_params
      params.require(:expected_income).permit(:name, :amount, :expected_on, :repeat, :funding_source_id, :note, :currency_code)
    end

    def prepare_form
      @sources = Current.household.funding_sources.active
    end

    # Live cash-ins from the last 90 days, newest first, for the "which
    # cash-in was this?" picker.
    def recent_cash_ins
      Current.household.entries.live.where(kind: "cash_in", occurred_at: 90.days.ago..)
        .includes(:postings, cash_in: :funding_source).newest_first.limit(50)
    end
end
