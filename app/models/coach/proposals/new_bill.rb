module Coach
  module Proposals
    # "Add a 45 internet bill due on the 15th every month" -> a new Bill, the
    # same way the Bills form adds one (a plan: no money moves until it is
    # paid).
    class NewBill < Base
      tool_description "Draft adding a bill the household has to pay (rent, internet, school fees). Work out the first due date from today. Nothing is added until the person confirms the card."
      tool_param :name, description: "What the bill is, e.g. Internet", required: true
      tool_param :amount, type: :number, description: "Amount due each time, in the household currency", required: true
      tool_param :envelope, description: "Name of the envelope that pays it", required: true
      tool_param :due_on, description: "First due date, YYYY-MM-DD", required: true
      tool_param :repeat, description: "none, weekly, monthly or yearly (default monthly)", required: false

      attribute :name, :string
      attribute :amount_cents, :integer
      attribute :envelope_id, :integer
      attribute :due_on, :date
      attribute :repeat, :string, default: "monthly"

      validate { check_envelope(:envelope_id, "The paying envelope", spendable: true) }
      validate :bill_valid

      def self.from_tool(args, household:, user:)
        envelope, error = Lookup.new(household).envelope!(args[:envelope], spendable: true)
        return error if error
        due, error = date_from(args[:due_on], "due date")
        return error if error

        new(household: household, user: user, name: args[:name].to_s.squish, amount_cents: cents_from(args[:amount]),
          envelope_id: envelope.id, due_on: due, repeat: args[:repeat].to_s.strip.downcase.presence || "monthly")
      end

      def summary
        "Add a bill: #{name}, #{money(amount_cents)} from #{envelope_label(envelope)}"
      end

      def detail
        first = date(due_on)
        case repeat
        when "none" then "Due once, on #{first}"
        else "First due #{first}, then #{repeat == "weekly" ? "every week" : repeat == "yearly" ? "every year" : "every month"}"
        end
      end

      def apply!
        bill = build_bill
        bill.save!
        Bills::Occurrences.ensure_for(household, from: bill.due_on, to: household.month_range.end.to_date + 1.month)
        { "text" => "Added the #{bill.name} bill. Nothing moves until you pay it.", "path" => Rails.application.routes.url_helpers.bill_path(bill) }
      end

      private
        def envelope = @envelope ||= find_envelope(envelope_id, spendable: true)

        def build_bill
          ::Bill.new(household: household, name: name, amount_cents: amount_cents, envelope: envelope, due_on: due_on, repeat: repeat, created_by: user)
        end

        def bill_valid
          return if envelope.nil?
          check_amount(:amount_cents)
          bill = build_bill
          return if bill.valid?
          bill.errors.each { |e| errors.add(:base, e.full_message) unless e.attribute == :amount }
        end
    end
  end
end
