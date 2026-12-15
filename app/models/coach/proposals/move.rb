module Coach
  module Proposals
    # "Move 20 from eating out to the piggy" -> Ledger::MoveCash (feeding the
    # piggy is a move into it).
    class Move < Base
      tool_description "Draft moving cash between two envelopes, including feeding the piggy bank. Nothing moves until the person confirms the card."
      tool_param :from, description: "Name of the envelope the notes come out of", required: true
      tool_param :to, description: "Name of the envelope they go into (\"piggy\" for the piggy bank)", required: true
      tool_param :amount, type: :number, description: "Amount in the household currency", required: true
      tool_param :note, description: "Why, in a few words", required: false

      attribute :from_id, :integer
      attribute :to_id, :integer
      attribute :amount_cents, :integer
      attribute :note, :string

      validate { check_envelope(:from_id, "The envelope the cash comes from") }
      validate { check_envelope(:to_id, "The envelope the cash goes to") }
      validate { errors.add(:base, "Pick two different envelopes.") if from_id && from_id == to_id }
      validate { check_amount(:amount_cents) }
      validates :note, length: { maximum: NOTE_LIMIT }

      def self.from_tool(args, household:, user:)
        lookup = Lookup.new(household)
        from, error = lookup.envelope!(args[:from])
        return error if error
        to, error = lookup.envelope!(args[:to])
        return error if error

        new(household: household, user: user, from_id: from.id, to_id: to.id,
          amount_cents: cents_from(args[:amount]), note: args[:note].to_s.squish.presence)
      end

      def summary
        "#{to.piggy? ? "Feed the piggy" : "Move"} #{money(amount_cents)} from #{envelope_label(from)}#{" to #{envelope_label(to)}" unless to.piggy?}#{": #{note}" if note.present?}"
      end

      def detail
        "#{from.name} #{money(from.balance_cents)} → #{money(from.balance_cents - amount_cents)}, " \
          "#{to.name} #{money(to.balance_cents)} → #{money(to.balance_cents + amount_cents)}"
      end

      def apply!
        entry = Ledger::MoveCash.call(household: household, user: user, from_id: from_id, to_id: to_id,
          amount_cents: amount_cents, note: note)
        { "text" => "Moved #{money(amount_cents)} from #{from.name} to #{to.name}.", "entry_id" => entry.id }
      end

      private
        def from = @from ||= find_envelope(from_id)
        def to = @to ||= find_envelope(to_id)
    end
  end
end
