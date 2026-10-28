module Api
  # The one place API JSON shapes are built (docs/api.md, "Objects"). Money is
  # always a pair: an integer `*_cents` field and a display string next to it
  # (`balance_cents: 5050, balance: "$50.50"`). Never exposes other members'
  # email addresses, sessions or settings.
  class Serializer
    attr_reader :household

    def initialize(household = nil, snapshot: nil)
      @household = household
      @snapshot = snapshot
    end

    def snapshot
      @snapshot ||= Ledger::Snapshot.new(household)
    end

    def money(cents)
      household.format_money(cents)
    end

    # { balance_cents: 5050, balance: "$50.50" }
    def amount(name, cents)
      { "#{name}_cents": cents, name => cents.nil? ? nil : money(cents) }
    end

    def me(user)
      {
        id: user.id, first_name: user.display_name, email_address: user.email_address,
        households: user.memberships.includes(:household).order(:id).map do |m|
          { id: m.household_id, name: m.household.name, role: m.role, demo: m.household.demo?, private: m.household.pocket? }
        end
      }
    end

    def household_brief(membership)
      h = membership.household
      # private: the token user's own pocket. Only its owner can ever see it.
      { id: h.id, name: h.name, role: membership.role, demo: h.demo?, private: h.pocket?, currency_code: h.currency_code,
        currency_symbol: h.currency_symbol, time_zone: h.time_zone, month_start_day: h.month_start_day }
    end

    # The table: what the home screen shows, in one call.
    def table(membership)
      range = snapshot.range
      household_brief(membership).merge(
        month: month_range(range),
        totals: {
          **amount(:cash_in_envelopes, snapshot.cash_in_envelopes_cents),
          **amount(:piggy, snapshot.piggy_cents),
          **amount(:spent_this_month, snapshot.spendable.sum { |e| snapshot.spent_cents(e) }),
          **amount(:exchange_cost_this_month, snapshot.exchange_cost_cents),
          **amount(:saved_this_month, snapshot.saved_cents)
        },
        envelopes: snapshot.envelopes.map { |e| envelope(e) },
        groups: envelope_groups,
        ious: ious,
        receipts_to_check: household.receipt_scans.to_check.count,
        streak_days: snapshot.streak_days
      )
    end

    def month_range(range)
      { starts_at: range.begin.iso8601, ends_at: range.end.iso8601, label: range.begin.strftime("%Y-%m") }
    end

    def envelope(e)
      data = {
        id: e.id, name: e.name, emoji: e.emoji.presence, kind: e.kind, color: e.color, position: e.position,
        group_id: e.envelope_group_id, archived: e.archived?, **amount(:balance, e.balance_cents)
      }
      if e.piggy?
        data.merge!(goal_name: e.goal_name, **amount(:goal, e.goal_cents))
      else
        data.merge!(
          **amount(:monthly_budget, e.monthly_budget_cents),
          **amount(:spent_this_month, snapshot.spent_cents(e)),
          **amount(:needs, snapshot.need_cents(e)),
          budget_state: snapshot.budget_state(e)
        )
      end
      data
    end

    def ious
      snapshot.ious.map { |i| iou(i) }
    end

    def iou(i)
      debtor, creditor = snapshot.envelope(i.debtor_id), snapshot.envelope(i.creditor_id)
      {
        debtor_envelope_id: i.debtor_id, debtor_envelope_name: debtor&.name,
        creditor_envelope_id: i.creditor_id, creditor_envelope_name: creditor&.name,
        **amount(:amount, i.amount_cents),
        summary: "#{debtor&.name} owes #{creditor&.name} #{money(i.amount_cents)}"
      }
    end

    # A named section of the table (BRIEF R5). envelope_ids are its active
    # envelopes in table order; cash is what they hold between them.
    def envelope_group(g)
      inside = snapshot.spendable.select { |e| e.envelope_group_id == g.id }
      { id: g.id, name: g.name, position: g.position, envelope_ids: inside.map(&:id), envelope_count: inside.size,
        **amount(:cash, inside.sum(&:balance_cents)) }
    end

    def envelope_groups
      household.envelope_groups.ordered.map { |g| envelope_group(g) }
    end

    # The whole arrangement: groups in order, then the envelopes in no group.
    def arrangement
      { groups: envelope_groups, ungrouped_envelope_ids: snapshot.spendable.reject(&:envelope_group_id).map(&:id) }
    end

    def funding_source(f)
      { id: f.id, name: f.name, archived: f.archived_at.present? }
    end

    def member(m)
      { id: m.user_id, first_name: m.user.display_name, role: m.role, joined_at: m.created_at.iso8601 }
    end

    def entry(e)
      source = e.reversal? ? e.reversed_entry : e
      data = {
        id: e.id, kind: e.kind, occurred_at: e.occurred_at.in_time_zone(household.zone).iso8601,
        note: e.note, summary: summary(e),
        created_by: { id: e.created_by_id, first_name: e.created_by.display_name },
        undone: e.voided?, reversal_of_entry_id: e.reversed_entry_id,
        has_receipt: e.receipt.attached?,
        postings: e.postings.sort_by(&:id).map { |p| posting(p) }
      }
      if (spend = source.spend)
        data[:spend] = {
          budget_envelope_id: spend.budget_envelope_id, budget_envelope_name: envelope_name(spend.budget_envelope_id),
          paid_from_envelope_id: spend.cash_envelope_id, paid_from_envelope_name: envelope_name(spend.cash_envelope_id),
          borrowed: spend.borrowed?, category: spend.category, receipt_scan_id: spend.receipt_scan_id,
          **amount(:amount, spend.amount_cents)
        }
      end
      if (ci = source.cash_in)
        data[:cash_in] = {
          funding_source_id: ci.funding_source_id, funding_source_name: ci.funding_source.name,
          **amount(:electronic, ci.electronic_cents), **amount(:cash, ci.cash_cents),
          **amount(:exchange_cost, ci.exchange_cost_cents)
        }
      end
      data
    end

    def posting(p)
      if p.account_type == "Envelope"
        { account: "envelope", envelope_id: p.envelope_id, envelope_name: envelope_name(p.envelope_id), **amount(:amount, p.amount_cents) }
      else
        { account: "external", external: p.account_id, **amount(:amount, p.amount_cents) }
      end
    end

    def cash_count(c)
      {
        id: c.id, envelope_id: c.envelope_id, envelope_name: envelope_name(c.envelope_id), matched: c.matched?,
        **amount(:counted, c.counted_cents), **amount(:expected, c.expected_cents),
        **amount(:difference, c.difference_cents), reason: c.reason, entry_id: c.entry_id
      }
    end

    def receipt_scan(s)
      {
        id: s.id, status: s.status, source: s.source, merchant: s.merchant, purchased_on: s.purchased_on&.iso8601,
        **amount(:total, s.total_cents), **amount(:lines_total, s.items_total_cents), error: s.error,
        created_at: s.created_at.iso8601, confirmed_at: s.confirmed_at&.iso8601,
        lines: s.items.map do |i|
          { name: i.name, **amount(:amount, i.amount_cents), envelope_id: i.envelope_id, envelope_name: envelope_name(i.envelope_id) }
        end,
        allocation: s.allocation.map { |id, cents| { envelope_id: id, envelope_name: envelope_name(id), **amount(:amount, cents) } },
        entry_ids: s.spends.map(&:entry_id)
      }
    end

    def token(session, plain: nil)
      {
        id: session.id, name: session.name, created_at: session.created_at.iso8601,
        last_used_at: session.last_used_at&.iso8601, token: plain
      }.compact
    end

    private
      def envelope_name(id)
        return nil if id.nil?
        snapshot.envelope(id)&.name
      end

      def summary(e)
        source = e.reversal? ? e.reversed_entry : e
        name = ->(id) { envelope_name(id.to_i) || "?" }
        text = case source.kind
        when "cash_in"
          "Cashed in #{money(source.cash_in.cash_cents)} from #{source.cash_in.funding_source.name}"
        when "spend"
          sp = source.spend
          base = "Spent #{money(sp.amount_cents)} from #{name.(sp.budget_envelope_id)}"
          base += " (paid with #{name.(sp.cash_envelope_id)} cash)" if sp.borrowed?
          base += ": #{source.note}" if source.note.present?
          base
        when "adjustment"
          p = source.envelope_postings.first
          "Count adjustment on #{name.(p&.account_id)}: #{p && p.amount_cents.positive? ? "+" : "-"}#{money(p&.amount_cents.to_i.abs)}"
        when "loan"
          "#{source.note.presence || "Piggy loan"} (#{money(source.envelope_postings.map(&:amount_cents).max_by(&:abs).to_i.abs)})"
        else
          from = source.envelope_postings.find { |p| p.amount_cents.negative? }
          to = source.envelope_postings.find { |p| p.amount_cents.positive? }
          verb = source.kind == "settle" ? "Squared up" : "Moved"
          "#{verb} #{money(to&.amount_cents.to_i)} from #{name.(from&.account_id)} to #{name.(to&.account_id)}"
        end
        e.reversal? ? "Undo: #{text}" : text
      end
  end
end
