module Mukando
  # A loan from the group's savings pool to one of its members (R26, R40, M7).
  #
  # One flat charge, set by the cycle's rules (never suggested by Dura, L-5):
  #   charge = round(principal x charge_bps), capped at the principal (L-2)
  #   total  = principal + charge, fixed when recorded, never recalculated
  # Due in full on the cycle's last day; part payments any time; no fines,
  # no compounding, nothing added for late payment (L-4).
  #
  # Its state follows its loan_out entry: pending until the borrower confirms,
  # void if the keeper reverses it. Repaid is the sum of CONFIRMED
  # loan_repayment entries, so an unconfirmed repayment never shrinks it (R23).
  class Loan < ApplicationRecord
    # L-3 / C-1: warn (never block) above 5.00% a year, compared before
    # rounding (F-1c). M18: one threshold for Phase 1 and pool loans.
    ANNUAL_WARNING_BPS = ::Loan::ANNUAL_WARNING_BPS

    belongs_to :group, class_name: "Mukando::Group", inverse_of: :loans
    belongs_to :cycle, class_name: "Mukando::Cycle", inverse_of: :loans
    belongs_to :borrower_member, class_name: "Mukando::Member"
    has_many :entries, class_name: "Mukando::Entry", inverse_of: :loan

    validates :principal_cents, numericality: { only_integer: true, greater_than: 0 }
    validates :charge_bps, numericality: { only_integer: true, in: 0..::Loan::MAX_RATE_BPS }
    validate -> { errors.add(:charge_cents, "can't be more than the amount lent") if charge_cents.to_i > principal_cents.to_i }

    def self.charge_for(principal_cents, charge_bps)
      [ ::Loan.interest_for(principal_cents, charge_bps), principal_cents ].min
    end

    # Whole months from lending to the due date, at least one.
    def self.months_between(lent_on, due_on)
      months = (due_on.year * 12 + due_on.month) - (lent_on.year * 12 + lent_on.month)
      months += 1 if due_on > lent_on.advance(months: months)
      [ months, 1 ].max
    end

    # L-3 / M7: the same IRR as Phase 1 (N21) with ONE payment of the total on
    # the due date: (1 + r)^months = total / principal, APR = r x 12, rounded
    # to a whole percent (half up). Equal to ::Loan.annual_equivalent_bps for
    # a one-month loan.
    def self.annual_equivalent_bps(principal_cents, charge_cents, months)
      (exact_annual_bps(principal_cents, charge_cents, months) / 100).round(half: :up) * 100
    end

    # The APR in basis points before rounding (C-1 compares this).
    def self.exact_annual_bps(principal_cents, charge_cents, months)
      return 0.0 if charge_cents.to_i <= 0 || principal_cents.to_i <= 0
      monthly = ((principal_cents + charge_cents).to_f / principal_cents)**(1.0 / months) - 1
      monthly * 120_000
    end

    # C-1 / M18: Phase 1's exact (whole-number, unrounded) test, with one
    # payment of the total on the due date.
    def self.high_annual_rate?(principal_cents, charge_cents, months)
      return false if charge_cents.to_i <= 0 || principal_cents.to_i <= 0
      ::Loan.payments_exceed_warning?(principal_cents, Array.new([ months.to_i, 1 ].max - 1, 0) + [ principal_cents + charge_cents ])
    end

    def disbursement = entries.find { it.kind == "loan_out" } || entries.find_by(kind: "loan_out")

    def state
      case disbursement&.status
      when "confirmed" then remaining_cents.positive? ? "open" : "repaid"
      when "reversed", nil then "void"
      else "pending"
      end
    end

    def pending? = state == "pending"
    def open? = state == "open"
    def void? = state == "void"
    def counts? = !void? # pending or later: it has used lendable money

    def repaid_cents = entries.select { it.kind == "loan_repayment" && it.confirmed? }.sum(&:amount_cents)
    def repayments_waiting_cents = entries.select { it.kind == "loan_repayment" && it.waiting? }.sum(&:amount_cents)
    # At share-out what is left comes off her share (M8, settled_from_share_cents).
    def remaining_cents = total_cents - repaid_cents - settled_from_share_cents
    # What is still outstanding once confirmed (stops double-recording a repayment).
    def unrecorded_cents = remaining_cents - repayments_waiting_cents

    def months = self.class.months_between(lent_on, due_on)
    def annual_equivalent_bps = self.class.annual_equivalent_bps(principal_cents, charge_cents, months)
    def high_annual_rate? = self.class.high_annual_rate?(principal_cents, charge_cents, months)
    def overdue?(today = group.today) = open? && today > due_on

    # Rulings 5.7, P2 loan warning, word for word (C-1): above 5.00% a year
    # only. The same words on the web and in the API.
    def rate_warning
      return nil unless high_annual_rate?
      "That's about #{::Loan.format_rate(annual_equivalent_bps)} a year: #{group.format_money(charge_cents)} on " \
        "#{group.format_money(principal_cents)}, repaid by #{Mukando.format_date(due_on)}. Zimbabwe's law limits interest on any loan, " \
        "including in a savings group, to 5% a year at present. Interest above that can't be enforced, and the borrower can " \
        "claim back what was paid above it for two years. The charge is your group's own rule. Dura doesn't set or advise on rates."
    end

    # L-1: these three are always shown together, in every view and export.
    def disclosure_lines
      [
        [ "Money lent", group.format_money(principal_cents) ],
        [ "Amount paid to borrower", group.format_money(principal_cents) ],
        [ "Interest rate (flat)", ::Loan.rate_line(charge_bps, annual_equivalent_bps) ]
      ]
    end
  end
end
