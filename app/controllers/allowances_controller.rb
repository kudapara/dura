# "Pay allowance": the household hands a member cash from an envelope. The
# household records a plain spend; the member's private pocket gets the cash
# in (Ledger::PayAllowance). Not available inside a pocket or the sample
# household (sample money must never reach the real pocket).
class AllowancesController < ApplicationController
  before_action -> { raise ActiveRecord::RecordNotFound unless Current.household&.allowances? }
  before_action :set_envelope

  def new
    prepare_form
  end

  def create
    entry = Ledger::PayAllowance.call(
      household: Current.household, user: Current.user, recipient_id: allowance_params[:recipient_id],
      amount_cents: Money.parse(allowance_params[:amount]), cash_envelope_id: @envelope.id,
      budget_envelope_id: @envelope.id, note: allowance_params[:note]
    )
    recipient = Current.household.users.find(allowance_params[:recipient_id])
    render_ledger_success(entry, effects: [
      [ "fly", 0, @envelope.id, nil ], [ "sfx", 0, "chaching" ],
      [ "toast", 400, "Allowance paid to #{recipient.display_name}: #{Current.household.format_money(entry.spend.amount_cents)}" ]
    ])
  end

  private
    def set_envelope
      @envelope = Current.household.envelopes.spendable.find(params[:envelope_id])
    end

    def prepare_form
      @members = Current.household.memberships.includes(:user).order(:id).map(&:user)
      @values = params[:allowance] ? allowance_params : {}
      @recipient_id = @values[:recipient_id].presence || (@members.first.id if @members.size == 1)
    end

    def allowance_params
      params.fetch(:allowance, {}).permit(:recipient_id, :amount, :note)
    end
end
