# The suggested payday split, as JSON for the cash-in sheet. It only suggests:
# the sheet pre-fills the split fields and the person edits and confirms.
class PaydayPlansController < ApplicationController
  def show
    cash = Money.parse(params[:cash].to_s)
    raise Ledger::Error, "Enter the cash you have first." unless cash.is_a?(Integer) && cash.positive?

    plan = Planning::Payday.new(Current.household, cash_cents: cash).call
    render json: {
      payday_on: plan[:payday_on].iso8601,
      allocated_cents: plan[:allocated_cents],
      unallocated_cents: plan[:unallocated_cents],
      lines: plan[:lines].map { |l| { envelope_id: l.envelope_id, name: l.name, amount_cents: l.amount_cents, reason: l.reason } }
    }
  rescue Ledger::Error => e
    render json: { error: e.message }, status: :unprocessable_entity
  end
end
