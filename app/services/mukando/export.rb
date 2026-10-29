require "csv"

module Mukando
  # R53 / M12: a member's own records in one group, as CSV, any time. Rows
  # are the entries that name her (as contributor, recipient, borrower or
  # share-out member) or a location she holds, with her own answer to each.
  # Other members appear by first name (or pseudonym), never by email. A
  # loans section carries the L-1 trio and the APR for each of her loans.
  class Export
    HEADER = %w[entry_id date cycle kind description amount round_part savings_part from to status recorded_by my_answer my_note note].freeze
    LOAN_HEADER = %w[loan_id cycle money_lent amount_paid_to_borrower interest_rate_flat_percent apr_percent total
      repaid settled_from_share_out left lent_on due_on state].freeze

    def initialize(member)
      @member, @group = member, member.group
    end

    def entries
      held = @group.locations.where(holder_member: @member).select(:id)
      @group.entries.where(member: @member).or(@group.entries.where(from_location_id: held))
        .or(@group.entries.where(to_location_id: held))
        .includes(:cycle, :member, :from_location, :to_location, :recorded_by_member, :confirmations, reverses: :member)
        .order(:occurred_on, :id)
    end

    def to_csv
      CSV.generate do |csv|
        csv << HEADER
        entries.each do |e|
          mine = e.confirmations.find { it.member_id == @member.id }
          csv << [ e.id, e.occurred_on.iso8601, e.cycle.number, e.kind, e.label, money(e.amount_cents),
            (money(e.round_cents) if e.kind == "contribution"), (money(e.savings_cents) if e.kind == "contribution"),
            e.from_location&.label, e.to_location&.label, e.status, e.recorded_by_member.display_name,
            mine&.state, mine&.note, e.note ]
        end
        loans_csv(csv)
      end
    end

    private
      def money(cents) = format("%.2f", cents / 100.0)
      def percent(bps) = (BigDecimal(bps) / 100).to_s("F").sub(/\.0\z/, "")

      def loans_csv(csv)
        loans = @group.loans.where(borrower_member: @member).includes(:entries, :cycle).order(:id).to_a
        return if loans.empty?
        csv << []
        csv << LOAN_HEADER
        loans.each do |l|
          csv << [ l.id, l.cycle.number, money(l.principal_cents), money(l.principal_cents), percent(l.charge_bps),
            percent(l.annual_equivalent_bps), money(l.total_cents), money(l.repaid_cents), money(l.settled_from_share_cents),
            money(l.remaining_cents), l.lent_on.iso8601, l.due_on.iso8601, l.state ]
        end
      end
  end
end
