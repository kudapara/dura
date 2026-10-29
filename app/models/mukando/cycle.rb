module Mukando
  # One round of the group (R37): one month per member, so everyone receives
  # the pot once. The rules are frozen at the start (R20, R44): changing them
  # raises; a new cycle can start with new rules.
  #
  # Month i (0-based) falls due on starts_on + i months, which is always the
  # group's contribution day. The cycle ends on the last month's due date:
  # pool loans are due then (M7) and the share-out can be finalised from then.
  class Cycle < ApplicationRecord
    STATUSES = %w[open closed].freeze
    RULES = %i[number round_cents savings_cents loan_charge_bps starts_on months].freeze

    attr_readonly(*RULES)

    belongs_to :group, class_name: "Mukando::Group", inverse_of: :cycles
    belongs_to :started_by_member, class_name: "Mukando::Member"
    belongs_to :closed_by_member, class_name: "Mukando::Member", optional: true
    has_many :turns, -> { order(:month_index) }, class_name: "Mukando::Turn", inverse_of: :cycle
    has_many :swaps, class_name: "Mukando::Swap", inverse_of: :cycle
    has_many :entries, class_name: "Mukando::Entry", inverse_of: :cycle
    has_many :loans, class_name: "Mukando::Loan", inverse_of: :cycle

    validates :status, inclusion: { in: STATUSES }
    validates :round_cents, numericality: { only_integer: true, greater_than: 0 }
    validates :savings_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
    validates :loan_charge_bps, numericality: { only_integer: true, in: 0..::Loan::MAX_RATE_BPS }
    validates :months, numericality: { only_integer: true, in: Group::MIN_MEMBERS..Group::MAX_MEMBERS }

    scope :open, -> { where(status: "open") }

    # C-2 / P2 cycle-start text: the APR of a loan taken on the first day and
    # due on the last (rulings 5.7, {apr_start}).
    def start_annual_equivalent_bps
      Loan.annual_equivalent_bps(100_00, Loan.charge_for(100_00, loan_charge_bps), Loan.months_between(starts_on, ends_on))
    end

    def open? = status == "open"
    def closed? = status == "closed"

    def contribution_cents = round_cents + savings_cents
    # M7: no savings, no pool to lend from.
    def lending? = savings_cents.positive?

    def due_on(month_index) = starts_on.advance(months: month_index)
    def ends_on = due_on(months - 1)
    def month_indexes = (0...months)

    # Months whose contribution day has come (they are owed if unpaid, R41).
    def due_month_indexes(today = group.today) = month_indexes.select { due_on(it) <= today }

    # The month under way on `today`, or nil before the first contribution day.
    def current_month_index(today = group.today) = due_month_indexes(today).last

    def turn_for(month_index) = turns.find { it.month_index == month_index }
    def recipient(month_index) = turn_for(month_index)&.member
    def participant_ids = turns.map(&:member_id)
    def participant?(member) = member && participant_ids.include?(member.id)

    # R20: the rules in plain words.
    def rules_lines
      fmt = ->(c) { group.format_money(c) }
      lines = [
        "#{months} months, one for each member, from #{Mukando.format_date(starts_on)} to #{Mukando.format_date(ends_on)}.",
        "Each month on day #{group.contribution_day}, every member pays #{fmt.(contribution_cents)}: " \
          "#{fmt.(round_cents)} to that month's recipient" +
          (lending? ? " and #{fmt.(savings_cents)} into the savings pool." : ".")
      ]
      lines << if lending?
        # Legal's R20 plain-words line (rulings 5.7), word for word.
        "Loans from the pool: #{::Loan.format_rate(loan_charge_bps)} of the amount borrowed, charged once, repaid by the end of the cycle."
      else
        "There is no savings pool, so no loans this cycle."
      end
      lines << "A missed payment shows as owed. There are no fines."
      lines << "At the end, each member gets back her savings plus a share of the loan charges, in proportion to what she saved, less anything she still owes." if lending?
      lines
    end
  end
end
