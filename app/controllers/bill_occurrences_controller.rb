# One due date of a bill: pay it (a normal spend from the bill's envelope),
# skip it, match a spend already recorded, or change just this one's amount.
# Every rule lives in the Bills::* services; this only reads params.
class BillOccurrencesController < ApplicationController
  before_action :set_bill
  before_action :set_occurrence
  rescue_from Ledger::Error, with: :bill_error

  # "This one": the amount of this due date only (Bills::EditOccurrence).
  def update
    Bills::EditOccurrence.call(occurrence: @occurrence, amount_cents: Money.parse(params[:amount].to_s))
    redirect_to bill_path(@bill), notice: "Changed this one only. The rest of the plan is as it was.", status: :see_other
  end

  def pay
    @amount = Money.to_input(@occurrence.remaining_cents)
  end

  # The payment itself: a normal spend from the bill's envelope (Bills::Pay).
  def record_payment
    # Warn before overspending the envelope (audit BILL-1). With JavaScript the
    # page warns as you type and sends overdraw=1; without it, this is the warning.
    amount = Money.parse(params[:amount].to_s)
    balance = @bill.envelope.balance_cents
    if amount.to_i > balance && params[:overdraw] != "1"
      @amount = params[:amount]
      @overdraw_warning = overdraw_message(amount, balance)
      return render(:pay, status: :unprocessable_entity)
    end
    entry = Bills::Pay.call(household: Current.household, user: Current.user, occurrence_id: @occurrence.id,
      amount_cents: Money.parse(params[:amount].to_s), note: params[:note])
    @occurrence.reload
    left = @occurrence.remaining_cents
    redirect_to bills_path, status: :see_other,
      notice: "Paid #{money(entry.spend.amount_cents)} for #{@bill.name}. #{left.positive? ? "#{money(left)} still due." : "That's it paid."}"
  end

  def skip
    Bills::Skip.call(occurrence: @occurrence, skip: true)
    redirect_to bill_path(@bill), notice: "Skipped this one. It won't count as due.", status: :see_other
  end

  def unskip
    Bills::Skip.call(occurrence: @occurrence, skip: false)
    redirect_to bill_path(@bill), notice: "This one is due again.", status: :see_other
  end

  def match
    @candidates = match_candidates
  end

  # Link a spend that was already recorded (Bills::Match). Nothing moves.
  def link_spend
    amount = params[:amount].presence && Money.parse(params[:amount].to_s)
    Bills::Match.call(household: Current.household, user: Current.user, occurrence_id: @occurrence.id,
      entry_id: params[:entry_id], amount_cents: amount)
    redirect_to bill_path(@bill), notice: "Matched. Nothing moved: that spend now pays this bill.", status: :see_other
  end

  private
    def overdraw_message(amount, balance)
      name = @bill.envelope.label
      balance.positive? ? "#{name} only holds #{money(balance)}. This is #{money(amount - balance)} more." :
        "#{name} is empty. This overspends it by #{money(amount - [ balance, 0 ].max)}."
    end

    # In the bill's currency (multi-currency: a bill has one).
    def money(cents) = Current.household.format_money(cents, @bill&.currency_code)
    def set_bill
      @bill = Current.household.bills.find(params[:bill_id])
    end

    def set_occurrence
      @occurrence = @bill.occurrences.find(params[:id])
    end

    # Live spends from the bill's own envelope in the last 90 days that aren't
    # already paying this occurrence.
    def match_candidates
      linked = @occurrence.payments.pluck(:entry_id)
      Current.household.entries.live.where(kind: "spend").joins(:spend)
        .where(spends: { budget_envelope_id: @bill.envelope_id })
        .where(occurred_at: 90.days.ago..).includes(:spend, :created_by).newest_first.limit(30)
        .reject { |e| linked.include?(e.id) }
    end

    def bill_error(error)
      redirect_to bill_path(@bill), alert: error.message, status: :see_other
    end
end
