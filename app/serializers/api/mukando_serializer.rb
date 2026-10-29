module Api
  # JSON shapes for mukando (savings groups, tmp/BRIEF.md M15; docs/api.md,
  # "Mukando"). Money is a pair, like everywhere in the API: `*_cents` and a
  # display string in the GROUP's currency. Months are counted from 1.
  #
  # Privacy (M11, C-9): members are first names and member ids only, never an
  # email, a user id or anything from a household. A dispute note is shown to
  # the keeper (who has to put it right) and to the member who wrote it; an
  # entry note to the keeper, its recorder and its confirmers (C-12 (c)).
  # Nothing here is ever handed to the AI.
  class MukandoSerializer
    attr_reader :group, :viewer

    # viewer: the token user's own (active) member row in this group.
    def initialize(group, viewer)
      @group, @viewer = group, viewer
    end

    def keeper? = group.keeper_member_id == viewer&.id

    # C-12 (c): an entry's note (reversal and write-off reasons included) goes
    # only to the keeper, the member who recorded it and the members asked to
    # confirm it, as on the web (the note is on the confirmation card).
    # Everyone else gets note: null.
    def sees_entry_note?(e)
      return false unless viewer
      keeper? || e.recorded_by_member_id == viewer.id || e.confirmations.any? { it.member_id == viewer.id }
    end

    def money(cents) = group.format_money(cents)

    def amount(name, cents)
      { "#{name}_cents": cents, name => cents.nil? ? nil : money(cents) }
    end

    def member(m)
      return nil unless m
      { id: m.id, first_name: m.display_name }
    end

    def member_detail(m)
      status = if m.active? then "active"
      elsif m.settling_only? then "withdrawn"
      else "former"
      end
      member(m).merge(keeper: m.id == group.keeper_member_id, you: m.id == viewer&.id, status: status,
        joined_on: m.joined_at.to_date.iso8601)
    end

    def location_brief(l)
      return nil unless l
      { id: l.id, label: l.label, kind: l.kind }
    end

    # The group as a list shows it.
    def group_brief(book = nil)
      cycle = group.open_cycle
      data = {
        id: group.id, name: group.name, currency_code: group.currency_code, currency_symbol: group.currency_symbol,
        contribution_day: group.contribution_day, time_zone: group.time_zone, today: group.today.iso8601,
        keeper: member(group.keeper), you: { member_id: viewer.id, keeper: keeper? },
        members_count: group.active_members.count, cycle: cycle && cycle(cycle)
      }
      if book
        data[:pool] = { **amount(:total, book.pool_total_cents), **amount(:waiting, book.pool_total_cents(book.pending)),
                        **amount(:disputed, book.pool_total_cents(book.disputed)) }
      end
      data
    end

    # R20: the frozen rules, in numbers and in plain words.
    def cycle(c)
      {
        number: c.number, status: c.status, starts_on: c.starts_on.iso8601, ends_on: c.ends_on.iso8601, months: c.months,
        current_month: c.current_month_index&.+(1),
        **amount(:round, c.round_cents), **amount(:savings, c.savings_cents), **amount(:contribution, c.contribution_cents),
        loan_charge: ::Loan.format_rate(c.loan_charge_bps), loan_charge_bps: c.loan_charge_bps, lending: c.lending?,
        rules: c.rules_lines
      }
    end

    # One month of the rotation: who gets the pot and who has paid.
    def month(m, today = group.today)
      cycle = m.rules
      due = m.due_on <= today
      {
        month: m.index + 1, due_on: m.due_on.iso8601, due: due, recipient: member(m.recipient),
        **amount(:pot, m.pot_cents), **amount(:paid_out, m.paid_out_cents), **amount(:payout_waiting, m.payout_waiting_cents),
        **amount(:left_to_pay_out, [ m.left_cents, 0 ].max),
        members: m.rows.map do |r|
          state = if r.round_paid_cents >= cycle.round_cents && r.savings_paid_cents >= cycle.savings_cents then "paid"
          elsif r.disputed_cents.positive? then "disputed"
          elsif r.pending_cents.positive? then "waiting"
          elsif r.paid_cents.positive? then "part"
          elsif due then "missing"
          else "not_due"
          end
          { member: member(r.member), state: state, **amount(:round_paid, r.round_paid_cents),
            **amount(:savings_paid, r.savings_paid_cents), **amount(:waiting, r.pending_cents), **amount(:disputed, r.disputed_cents) }
        end
      }
    end

    # R32: my position, with the share-out line it adds up to (M20 #3).
    def position(p, line)
      {
        member: member(p.member),
        **amount(:paid_in, p.contributed_cents), **amount(:paid_in_waiting, p.contributed_pending_cents),
        **amount(:paid_in_disputed, p.contributed_disputed_cents),
        **amount(:owed, p.owed_cents), **amount(:round_owed, p.round_owed_cents), **amount(:savings_owed, p.savings_owed_cents),
        # M20 #4: how much of what she owes is a payment waiting for her own confirmation.
        **amount(:owed_cleared_by_confirming, p.owed_clearing_cents),
        payout_month: p.payout_month_index&.+(1), payout_due_on: p.payout_due_on&.iso8601,
        **amount(:payout_received, p.payout_received_cents), **amount(:loans_owed, p.loan_owed_cents),
        share_out_if_ended_today: line && share_out_line(line)
      }
    end

    def share_out_line(line)
      h = line.is_a?(Hash) ? line.symbolize_keys : line.to_h
      m = line.is_a?(Hash) ? group.members.find_by(id: h[:member_id]) : line.member
      net = h[:net_cents]
      {
        member: member(m), **amount(:net, net), **amount(:still_owes, [ -net, 0 ].max),
        **amount(:savings_in, h[:savings_in_cents]), **amount(:share_of_charges, h[:interest_cents]),
        **amount(:pot_still_due, h[:pot_due_cents]), **amount(:round_owed_to_you, h[:round_due_in_cents]),
        **amount(:loans_owed, h[:loan_owed_cents]), **amount(:round_you_owe, h[:round_owed_cents]),
        **amount(:missed_savings, h[:missed_savings_cents]), **amount(:written_off, h[:written_off_cents].to_i),
        **amount(:write_off_share, h[:write_off_share_cents].to_i)
      }
    end

    def entry(e, detail: false)
      data = {
        id: e.id, kind: e.kind, status: e.status, summary: e.label, **amount(:amount, e.amount_cents),
        occurred_on: e.occurred_on.iso8601, cycle: e.cycle.number, month: e.month_index&.+(1),
        member: member(e.member), from_location: location_brief(e.from_location), to_location: location_brief(e.to_location),
        loan_id: e.loan_id, reverses_id: e.reverses_id, recorded_by: member(e.recorded_by_member),
        waiting_on: e.confirmations.select(&:pending?).map { member(it.member) }
      }
      data.merge!(**amount(:round, e.round_cents), **amount(:savings, e.savings_cents)) if e.kind == "contribution"
      return data unless detail

      data.merge(
        note: (e.note if sees_entry_note?(e)),
        confirmations: e.confirmations.map do |c|
          row = { member: member(c.member), state: c.state, decided_at: c.decided_at&.iso8601 }
          row[:note] = c.note if keeper? || c.member_id == viewer&.id
          row
        end
      )
    end

    # A confirmation waiting for the viewer, with the entry it is about.
    def confirmation(c)
      e = c.entry
      s = e.group_id == group.id ? self : self.class.new(e.group, c.member)
      { id: c.id, group: { id: e.group.id, name: e.group.name }, entry: s.entry(e),
        loan: e.loan && e.kind == "loan_out" ? s.loan(e.loan) : nil }
    end

    # [location, confirmed, pending change, disputed change] (Book#by_location).
    def location(row)
      l, confirmed, pending, disputed = row
      { id: l.id, label: l.label, kind: l.kind, holder: member(l.holder_member), archived: l.archived_at.present?,
        **amount(:balance, confirmed), **amount(:waiting_change, pending), **amount(:disputed_change, disputed) }
    end

    # L-1: money lent, amount paid to the borrower and the flat rate always
    # together, with the APR and, above 5% a year, Legal's warning (C-1).
    # C-11: factual (what was lent, what is left, by when).
    def loan(l)
      {
        id: l.id, cycle: l.cycle.number, borrower: member(l.borrower_member), state: l.state,
        **amount(:money_lent, l.principal_cents), **amount(:amount_paid_to_borrower, l.principal_cents),
        interest_rate_flat: ::Loan.format_rate(l.charge_bps), interest_rate_flat_bps: l.charge_bps,
        annual_equivalent: ::Loan.format_rate(l.annual_equivalent_bps), annual_equivalent_bps: l.annual_equivalent_bps,
        high_annual_rate: l.high_annual_rate?, rate_warning: l.rate_warning,
        **amount(:charge, l.charge_cents), **amount(:total, l.total_cents),
        **amount(:repaid, l.repaid_cents), **amount(:repayments_waiting, l.repayments_waiting_cents),
        **amount(:settled_from_share_out, l.settled_from_share_cents), **amount(:left_to_repay, [ l.remaining_cents, 0 ].max),
        lent_on: l.lent_on.iso8601, due_on: l.due_on.iso8601, past_due_date: l.overdue?
      }
    end

    def swap(s)
      { id: s.id, status: s.status, asked_by: member(s.asked_by_member), with: member(s.with_member),
        asked_at: s.created_at.iso8601, decided_at: s.decided_at&.iso8601 }
    end
  end
end
