module Ledger
  # Pay a member an allowance (PRD addendum: private pockets). In one
  # transaction:
  #   * the household records a plain spend, "Allowance → <name>", category
  #     "allowance", from the chosen envelope's cash;
  #   * the recipient's private pocket (created on first use) gets the same
  #     amount as a cash-in from "Allowance from <household>", into its first
  #     spendable envelope;
  #   * an AllowanceTransfer links the two, so undoing the spend undoes the
  #     cash-in (Ledger::Reverse).
  # The household side only ever sees the spend. Error messages never mention
  # the pocket's balances or entries.
  class PayAllowance < Base
    CATEGORY = "allowance".freeze

    def initialize(household:, user:, recipient_id:, amount_cents:, cash_envelope_id:, budget_envelope_id: nil,
                   note: nil, occurred_at: nil)
      super(household:, user:)
      @recipient_id = recipient_id
      @amount_cents = amount_cents
      @cash_envelope_id = cash_envelope_id
      @budget_envelope_id = budget_envelope_id.presence || cash_envelope_id
      @note = note.to_s.strip.presence
      @occurred_at = occurred_at
    end

    def self.note_for(recipient, note = nil)
      [ "Allowance → #{recipient.display_name}", note.presence ].compact.join(": ")
    end

    private
      def perform
        raise Ledger::Error, "Allowances are paid from a shared household." if household.pocket?
        # Sample money never reaches a real book (the pocket is real).
        raise Ledger::Error, "Allowances can't be paid from the sample household." if household.demo?
        recipient = recipient!
        positive_amount!(@amount_cents)

        spend = Ledger::RecordSpend.new(household:, user:, budget_envelope_id: @budget_envelope_id,
          cash_envelope_id: @cash_envelope_id, amount_cents: @amount_cents, note: self.class.note_for(recipient, @note),
          category: CATEGORY, occurred_at: @occurred_at).send(:silently).call

        pocket = Users::Pocket.find_or_create_for(recipient, like: household)
        # R16: the allowance is in the cash envelope's currency, and the
        # pocket must hold that currency. Same privacy-safe refusal as ever.
        code = spend.postings.first.currency_code
        unless pocket.currency_code == household.currency_code && pocket.currency_symbol == household.currency_symbol
          raise Ledger::Error, refusal(recipient)
        end
        envelope = pocket.envelopes.spendable.ordered.find_by(currency_code: code) ||
          (pocket.piggy if pocket.piggy&.currency_code == code) or raise(Ledger::Error, refusal(recipient))

        cash_in = Ledger::RecordCashIn.new(household: pocket, user: recipient, funding_source_id: funding_source(pocket).id,
          cash_cents: @amount_cents, electronic_cents: @amount_cents, splits: { envelope.id => @amount_cents },
          note: @note, occurred_at: @occurred_at).call

        AllowanceTransfer.create!(household: household, pocket: pocket, recipient: recipient, created_by: user,
          spend_entry: spend, cash_in_entry: cash_in, amount_cents: @amount_cents)
        spend
      end

      def recipient!
        raise Ledger::Error, "Pick who gets the allowance." if @recipient_id.blank?
        household.memberships.includes(:user).find_by(user_id: @recipient_id)&.user ||
          raise(Ledger::Error, "Pick someone in #{household.name}.")
      end

      # One message for every pocket-side refusal, so the payer learns nothing
      # about the recipient's pocket. The recipient gets the actionable reason.
      def refusal(recipient)
        if recipient == user
          "Your private pocket uses a different currency from #{household.name}, so it can't take this allowance."
        else
          "#{recipient.display_name}'s allowance can't be recorded from #{household.name}."
        end
      end

      def funding_source(pocket)
        name = "Allowance from #{household.name}".truncate(40)
        source = pocket.funding_sources.find_or_create_by!(name: name)
        source.update!(archived_at: nil) if source.archived_at
        source
      end
  end
end
