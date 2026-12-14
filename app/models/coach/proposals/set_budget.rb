module Coach
  module Proposals
    # "Make groceries 250 a month" -> the envelope's monthly budget, the same
    # field the envelope form saves.
    class SetBudget < Base
      tool_description "Draft setting an envelope's monthly budget (0 removes it). Nothing changes until the person confirms the card."
      tool_param :envelope, description: "Name of the envelope", required: true
      tool_param :amount, type: :number, description: "Monthly budget in the household currency", required: true

      attribute :envelope_id, :integer
      attribute :monthly_budget_cents, :integer

      validate { check_envelope(:envelope_id, "The envelope", spendable: true) }
      validate { check_amount(:monthly_budget_cents, "The budget", allow_zero: true) }

      def self.from_tool(args, household:, user:)
        envelope, error = Lookup.new(household).envelope!(args[:envelope], spendable: true)
        return error if error
        new(household: household, user: user, envelope_id: envelope.id, monthly_budget_cents: cents_from(args[:amount]))
      end

      def summary
        monthly_budget_cents.zero? ? "Remove #{envelope_label(envelope)}'s monthly budget" : "Set #{envelope_label(envelope)}'s monthly budget to #{money(monthly_budget_cents)}"
      end

      def detail = "Now #{envelope.budget? ? money(envelope.monthly_budget_cents) : "no budget"}"

      def apply!
        envelope.update!(monthly_budget_cents: monthly_budget_cents)
        { "text" => "#{envelope.name}'s monthly budget is now #{monthly_budget_cents.zero? ? "off" : money(monthly_budget_cents)}.",
          "path" => Rails.application.routes.url_helpers.edit_envelope_path(envelope) }
      end

      private
        def envelope = @envelope ||= find_envelope(envelope_id, spendable: true)
    end
  end
end
