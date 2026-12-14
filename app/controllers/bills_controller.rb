# Bills on the web: the plan of what the household has committed to pay, with
# due dates, grouped by what needs attention. Paying a bill goes through
# Bills::Pay (a normal spend); this controller only reads params and says what
# happened. Everything loads through Current.household, so another household's
# id is a 404.
class BillsController < ApplicationController
  before_action :set_bill, only: %i[show edit update archive]

  def index
    @snapshot = Ledger::Snapshot.new(Current.household)
    @month = Bills::Month.new(Current.household).prepare_page!
  end

  def show
    Bills::Occurrences.ensure_for(Current.household, from: @bill.due_on,
      to: [ Current.household.today + 7, Current.household.month_range.end.to_date ].max)
    @occurrences = @bill.occurrences.includes(:household, payments: { entry: :spend }).ordered
  end

  def new
    @bill = Current.household.bills.new(due_on: Current.household.today, repeat: "monthly")
    prepare_form
  end

  def create
    @bill = Current.household.bills.new(bill_params)
    @bill.created_by = Current.user
    if @bill.save
      Bills::Occurrences.ensure_for(Current.household, from: @bill.due_on,
        to: Current.household.month_range.end.to_date + 1.month)
      redirect_to bills_path, status: :see_other,
        notice: "Added #{@bill.name}. First due #{l(@bill.due_on, format: :short)}. Nothing moves until you pay it."
    else
      prepare_form
      render :new, status: :unprocessable_entity
    end
  end

  def edit = prepare_form

  def update
    Bills::Edit.call(bill: @bill, attributes: bill_params)
    redirect_to bill_path(@bill), notice: "Saved. Future due dates follow the change.", status: :see_other
  rescue ActiveRecord::RecordInvalid
    prepare_form
    render :edit, status: :unprocessable_entity
  end

  # Archive, never delete: past due dates and their payments stay as history.
  def archive
    @bill.update!(archived_at: Time.current)
    redirect_to bills_path, notice: "#{@bill.name} archived. Its history stays.", status: :see_other
  end

  private
    def set_bill
      @bill = Current.household.bills.find(params[:id])
    end

    def bill_params
      params.require(:bill).permit(:name, :amount, :due_on, :repeat, :envelope_id, :note)
    end

    def prepare_form
      @snapshot = Ledger::Snapshot.new(Current.household)
      @envelopes = @snapshot.spendable
    end
end
