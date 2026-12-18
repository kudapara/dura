module Investments
  # Record a payment into an investment. One ledger entry:
  #
  #   paying envelope      -(principal + charges)
  #   external:investments +principal   what went toward it
  #   external:expense     +charges     bank charges, fees, taxes
  #
  # principal may be zero (tax or a fee paid on its own) and so may the
  # charges, but not both. Each charge names a cost type: an id from the
  # household's list, or a name, which finds the type called that or adds it.
  # Like a spend, the payment may take the envelope below zero.
  #
  # Nothing is stored on the investment: its totals are the sum of the
  # payments not yet undone (Investments::Summary), so Ledger::Reverse undoes
  # a payment with no help from here.
  class Pay < Ledger::Base
    Charge = Struct.new(:type, :amount_cents)

    def initialize(investment:, user:, envelope_id:, principal_cents: 0, charges: [], note: nil, occurred_at: nil)
      super(household: investment.household, user: user)
      @investment = investment
      @envelope_id = envelope_id
      @principal_cents = principal_cents
      @charges = charges
      @note = note
      @occurred_at = occurred_at
    end

    private
      def perform
        @investment.lock!
        raise Ledger::Error, "#{@investment.name} is archived. Reopen it first." unless @investment.active?
        envelope = envelope!(@envelope_id, allow_piggy: false)
        if envelope.currency_code != @investment.currency_code
          raise Ledger::Error, "#{envelope.name} holds #{envelope.currency.name} and #{@investment.name} is paid in " \
            "#{household.currency_for(@investment.currency_code).name}. Change the money first, then pay."
        end
        unless @principal_cents.is_a?(Integer) && !@principal_cents.negative?
          raise Ledger::Error, "The amount must be a number, zero or more."
        end
        charges = resolve_charges
        charges_cents = charges.sum(&:amount_cents)
        total = @principal_cents + charges_cents
        raise Ledger::Error, "Enter how much went toward it, or a cost." unless total.positive?

        entry = new_entry("investment", note: @note, occurred_at: @occurred_at)
        code = envelope.currency_code
        add_posting(entry, "Envelope", envelope.id, -total, currency: code)
        add_posting(entry, "External", "investments", @principal_cents, currency: code)
        add_posting(entry, "External", "expense", charges_cents, currency: code)
        payment = entry.build_investment_payment(household: household, investment: @investment, envelope: envelope,
          principal_cents: @principal_cents, charges_cents: charges_cents, currency_code: code)
        charges.each { payment.charges.build(household: household, charge_type: it.type, amount_cents: it.amount_cents) }
        save_and_apply!(entry)
      end

      # Blank and zero lines are dropped; two lines of one type are added
      # together, so the history has one line per cost type.
      def resolve_charges
        types = ChargeType.for(household).index_by(&:id)
        merged = {}
        Array(@charges).each do |line|
          line = line.to_h.symbolize_keys
          cents = line[:amount_cents]
          next if cents.nil? || cents == 0
          raise Ledger::Error, "Each cost must be a number more than zero." unless cents.is_a?(Integer) && cents.positive?
          type = if line[:charge_type_id].present?
            types[line[:charge_type_id].to_i] or raise Ledger::Error, "That cost type isn't on this household's list."
          elsif line[:name].to_s.squish.present?
            begin
              ChargeType.named(household, line[:name], category: line[:category].presence || "fee")
            rescue ActiveRecord::RecordInvalid => e
              raise Ledger::Error, "Cost type: #{e.record.errors.full_messages.to_sentence}."
            end
          else
            raise Ledger::Error, "Say what each cost was for."
          end
          (merged[type.id] ||= Charge.new(type, 0)).amount_cents += cents
        end
        merged.values
      end
  end
end
