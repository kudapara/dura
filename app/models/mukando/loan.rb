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
    # L-3: warn (never block) above this APR. Set from Harvey's F-1 ruling
    # (H2); 60% until then (M7).
    ANNUAL_WARNING_BPS = 6_000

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
      return 0 if charge_cents.to_i <= 0 || principal_cents.to_i <= 0
      monthly = ((principal_cents + charge_cents).to_f / principal_cents)**(1.0 / months) - 1
      (monthly * 1200).round(half: :up) * 100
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
    def high_annual_rate? = annual_equivalent_bps > ANNUAL_WARNING_BPS
    def overdue?(today = group.today) = open? && today > due_on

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
