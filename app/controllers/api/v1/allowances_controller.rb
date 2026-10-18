module Api
  module V1
    # Pay a member their allowance from an envelope's cash.
    #   { member_id, amount, envelope_id, paid_from_envelope_id, note, occurred_at }
    # The household records a spend ("Allowance → Kuda"); the member's private
    # pocket gets the cash in. The answer shows the household side only.
    # Not available inside a private pocket or the sample household (404).
    class AllowancesController < HouseholdController
      before_action -> { raise ActiveRecord::RecordNotFound unless household.allowances? }

      def create
        budget_id = household.envelopes.find(params.require(:envelope_id)).id
        recipient = household.memberships.find_by!(user_id: params.require(:member_id)).user
        entry = Ledger::PayAllowance.call(
          household: household, user: Current.user, recipient_id: recipient.id, amount_cents: require_cents!(:amount),
          budget_envelope_id: budget_id, cash_envelope_id: envelope_id_param(:paid_from_envelope_id) || budget_id,
          note: params[:note], occurred_at: occurred_at_param
        )
        render_write(entry, extra: { allowance: { member_id: recipient.id, first_name: recipient.display_name,
          **fresh_serializer.amount(:amount, entry.spend.amount_cents) } })
      end
    end
  end
end
