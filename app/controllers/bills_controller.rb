# Bills on the web: the plan of what the household has committed to pay, with
# due dates, grouped by what needs attention. Paying a bill goes through
# Bills::Pay (a normal spend); this controller only reads params and says what
# happened. Everything loads through Current.household, so another household's
# id is a 404.
#
# Whose a bill is (Bills::Responsibility) comes in with the form as
# bill[split], bill[member_ids][] and bill[shares][<user id>]. The member
# filter (MemberFilter) narrows the month to one person's bills and figures.
class BillsController < ApplicationController
  include MemberFilter

  before_action :set_bill, only: %i[show edit update archive]

  def index
    @snapshot = Ledger::Snapshot.new(Current.household)
    @month = Bills::Month.new(Current.household, member_id: member_filter_user_id).prepare_page!
  end

  def show
    Bills::Occurrences.ensure_for(Current.household, from: @bill.due_on,
      to: [ Current.household.today + 7, Current.household.month_range.end.to_date ].max)
    @occurrences = @bill.occurrences.includes(:household, payments: { entry: %i[spend created_by] }).ordered
    @members = Ledger::Snapshot.new(Current.household).members
  end

  def new
    @bill = Current.household.bills.new(due_on: Current.household.today, repeat: "monthly")
    # A suggestion from "What we buy" arrives filled in; the person still saves it.
    @bill.assign_attributes(params.fetch(:bill, {}).permit(:name, :amount, :repeat, :due_on).to_h.compact_blank)
    prepare_form
  end

  def create
    @bill = Bills::Create.call(household: Current.household, user: Current.user, attributes: bill_params,
      responsibility: responsibility_params)
    redirect_to bills_path, status: :see_other,
      notice: "Added #{@bill.name}. First due #{l(@bill.due_on, format: :short)}. Nothing moves until you pay it."
  rescue ActiveRecord::RecordInvalid => e
    @bill = e.record # rolled back: a new record again, with its errors
    prepare_form
    render :new, status: :unprocessable_entity
  end

  def edit = prepare_form

  def update
    Bills::Edit.call(bill: @bill, attributes: bill_params, responsibility: responsibility_params)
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
      @bill = Current.household.bills.includes(:shares).find(params[:id])
    end

    def bill_params
      params.require(:bill).permit(:name, :amount, :due_on, :repeat, :envelope_id, :note)
    end

    # Who pays it: everyone, some members (equal shares) or custom shares in
    # currency units (Money.parse). Absent (an older form, the API without
    # split) leaves it as it is.
    def responsibility_params
      return nil unless params[:bill]&.key?(:split)
      split = params[:bill][:split].to_s
      {
        split: split,
        user_ids: split == "equal" ? Array(params[:bill][:member_ids]) : nil,
        shares: split == "custom" ? custom_shares_params : nil
      }
    end

    # bill[shares][<user id>] = amount: scalar values only, one per key sent.
    # Bills::Responsibility refuses anyone who isn't a member.
    def custom_shares_params
      raw = params[:bill][:shares]
      return {} unless raw.respond_to?(:keys)
      raw.permit(*raw.keys).to_h.transform_keys(&:to_i).transform_values { |v| v.present? ? Money.parse(v.to_s) : nil }
    end

    def prepare_form
      @snapshot = Ledger::Snapshot.new(Current.household)
      @envelopes = @snapshot.spendable
      @members = @snapshot.members
      @proposed = responsibility_params
    end
end
