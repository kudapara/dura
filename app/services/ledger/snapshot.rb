module Ledger
  # Read model for the Table and month summary: balances come from the cache,
  # budget usage and exchange cost from the month's live entries.
  class Snapshot
    attr_reader :household, :range

    def initialize(household, at: Time.current)
      @household = household
      @range = household.month_range(at)
    end

    def envelopes
      @envelopes ||= household.envelopes.active.ordered.includes(:owner).to_a
    end

    def spendable = envelopes.reject(&:piggy?)

    # --- Per person (the member filter on the table) -------------------------
    # Envelope ownership is a label: these only narrow what is drawn, never
    # what a member may see or spend from.

    EnvelopeTotals = Struct.new(:cash_cents, :budget_cents, :spent_cents, keyword_init: true)

    def members
      @members ||= household.memberships.includes(:user).order(:user_id).map(&:user)
    end

    def member_ids = members.map(&:id)

    # The spendable envelopes a member keeps (nil: every envelope).
    def spendable_for(user_id) = user_id ? spendable.select { it.owner_id == user_id } : spendable

    # Cash held, monthly budget and spent this month, over a list of envelopes.
    # Multi-currency: the plain figures are the home currency's only, never a
    # sum across currencies (each envelope's own line says its currency).
    def envelope_totals(list)
      list = list.select { it.currency_code == household.currency_code } if multi_currency?
      EnvelopeTotals.new(cash_cents: list.sum(&:balance_cents), budget_cents: list.sum(&:monthly_budget_cents),
        spent_cents: list.sum { spent_cents(it) })
    end

    def envelope_totals_for(user_id) = envelope_totals(spendable_for(user_id))

    # Envelope groups (the Groups table style): the household's groups in
    # order, the spendable envelopes in each (in table order), and the rest.
    def groups
      @groups ||= household.envelope_groups.ordered.to_a
    end

    def in_group(group) = spendable.select { it.envelope_group_id == group.id }
    def ungrouped = spendable.select { it.envelope_group_id.nil? }
    def piggy = envelopes.find(&:piggy?)

    def envelope(id) = by_id[id.to_i]

    def by_id
      @by_id ||= household.envelopes.index_by(&:id)
    end

    # Never a sum across currencies (D8). The plain *_cents totals are the
    # home currency's; a single-currency household's are exactly as before.
    # The *_by_currency maps hold every currency, home first.
    def home = household.currency_code
    def multi_currency? = envelopes.any? { it.currency_code != home }
    def currency_codes = ordered_codes(envelopes.map(&:currency_code))

    def cash_by_currency = by_currency(spendable) { |e| e.balance_cents }
    def cash_in_envelopes_cents = cash_by_currency[home].to_i
    def piggy_cents = piggy&.balance_cents.to_i

    def spent_by_currency
      by_currency(spendable) { |e| spent_cents(e) }
    end

    def spent_cents(envelope)
      spent_by_envelope[envelope.id].to_i
    end

    def spent_by_envelope
      @spent_by_envelope ||= household.spends.joins(:entry)
        .where(entries: { voided_at: nil, occurred_at: range })
        .group(:budget_envelope_id).sum(:amount_cents)
    end

    def exchange_cost_cents = exchange_cost_by_currency[home].to_i

    # Lost to exchanging, per currency: the gap on same-currency cash-ins plus
    # fees changers kept on exchanges, each in the currency it was lost in.
    def exchange_cost_by_currency
      @exchange_cost_by_currency ||= begin
        costs = household.cash_ins.joins(:entry).where(entries: { voided_at: nil, occurred_at: range })
          .where("cash_ins.electronic_currency_code = cash_ins.currency_code")
          .group(:currency_code).sum("cash_ins.electronic_cents - cash_ins.cash_cents")
        fees = household.exchanges.joins(:entry).where(entries: { voided_at: nil, occurred_at: range })
          .group(:from_currency_code).sum(:fee_cents)
        merged = costs.merge(fees) { |_, a, b| a + b }.transform_values(&:to_i)
        ordered_codes(merged.keys).index_with { merged[it] }
      end
    end

    # R9: what was forgiven this month. Write-offs move no cash, so this is
    # shown on its own, never folded into a balance.
    def forgiven_cents
      @forgiven_cents ||= household.write_offs.joins(:entry)
        .where(entries: { voided_at: nil, occurred_at: range })
        .sum(:amount_cents).to_i
    end

    # Paid into investments this month, per currency: what went toward them
    # and the extra costs on top. Not spending against any envelope's budget,
    # so the month summary shows it on its own line.
    InvestedTotals = Struct.new(:principal_cents, :charges_cents) do
      def total_cents = principal_cents + charges_cents
    end

    def invested_by_currency
      @invested_by_currency ||= begin
        rows = household.investment_payments.joins(:entry).where(entries: { voided_at: nil, occurred_at: range })
          .group(:currency_code).pluck(:currency_code, Arel.sql("SUM(principal_cents)"), Arel.sql("SUM(charges_cents)"))
          .to_h { |code, principal, charges| [ code, InvestedTotals.new(principal.to_i, charges.to_i) ] }
        ordered_codes(rows.keys).index_with { rows[it] }
      end
    end

    def exchange_cost_for(r)
      household.cash_ins.joins(:entry).where(entries: { voided_at: nil, occurred_at: r })
        .where(currency_code: home, electronic_currency_code: home)
        .sum("cash_ins.electronic_cents - cash_ins.cash_cents").to_i
    end

    # Cash that came in this month (the hero's "+$320.00 this month"), home
    # currency only; cashed_in_by_currency has every currency, home first.
    def cashed_in_cents = cashed_in_by_currency[home].to_i

    def cashed_in_by_currency
      @cashed_in_by_currency ||= begin
        sums = household.cash_ins.joins(:entry).where(entries: { voided_at: nil, occurred_at: range })
          .group(:currency_code).sum(:cash_cents).transform_values(&:to_i)
        ordered_codes(sums.keys).index_with { sums[it] }
      end
    end

    # Spent this month across every home-currency envelope (never a sum
    # across currencies, D8).
    def spent_total_cents = spent_by_currency[home].to_i

    def electronic_cents = electronic_by_currency[home].to_i

    # What arrived electronically, in the currency it arrived in.
    def electronic_by_currency
      @electronic_by_currency ||= begin
        sums = household.cash_ins.joins(:entry).where(entries: { voided_at: nil, occurred_at: range })
          .group(:electronic_currency_code).sum(:electronic_cents).transform_values(&:to_i)
        ordered_codes(sums.keys).index_with { sums[it] }
      end
    end

    # The "≈" line (K6, R21): a display-only home-currency figure for
    # per-currency amounts, at the last rate the household used.
    def approx_home(amounts) = Ledger::HomeTotal.new(household).call(amounts)

    # Net cash that went into the piggy this month (moves, cash-ins, undo).
    def saved_cents
      return 0 unless piggy
      household.postings.joins(:entry).where(account_type: "Envelope", account_id: piggy.id.to_s,
        entries: { occurred_at: range, kind: %w[cash_in move settle] }).sum(:amount_cents).to_i
    end

    # N2 / R13: what open loans still owe the piggy (principal + interest).
    # Shown next to the piggy's cash, never added to it: milestones and goal
    # progress (piggy_pct) use the cash only (R14, AE4).
    def lent_out_cents
      @lent_out_cents ||= household.loans.outstanding.includes(:household).sum(&:remaining_cents)
    end

    def ious
      @ious ||= Ious::Calculator.new(household).call.select { |i| by_id[i.debtor_id] && by_id[i.creditor_id] }
    end

    # Bills (the plan, not money): what this month's due dates still expect out
    # of each envelope. Occurrences are materialised by the caller
    # (Bills::Occurrences); this only reads rows that exist.
    def bills_promised
      @bills_promised ||= household.bill_occurrences.includes(:bill, payments: :entry)
        .where(due_on: range.begin.to_date..(range.end.to_date - 1))
        .reject(&:skipped?)
        .group_by { |o| o.bill.envelope_id }
        .transform_values { |os| os.sum(&:remaining_cents) }
    end

    def promised_cents(envelope) = bills_promised[envelope.id].to_i

    # Unpaid bill occurrences in the next week, for the strip on the table.
    def bills_due_soon
      @bills_due_soon ||= household.bill_occurrences.includes({ bill: :shares }, payments: :entry)
        .where(due_on: household.today..(household.today + 7)).ordered
        .select { |o| o.open? && !o.bill.archived? }
    end

    # One member's part of what is due this week (Bills::Month.person_split).
    # Home currency only (never a sum across currencies, D8); the by-currency
    # map holds every currency due this week, home first.
    def share_due_soon_cents(user_id) = share_due_soon_by_currency(user_id)[home].to_i

    def share_due_soon_by_currency(user_id)
      sums = bills_due_soon.group_by { it.bill.currency_code }
        .transform_values { |os| os.sum { |o| Bills::Month.person_split(o, member_ids).owed[user_id].to_i } }
      ordered_codes([ home ] + sums.keys).index_with { sums[it].to_i }
    end

    # Money still needed to cover the month's budget (prototype "needs X").
    def need_cents(envelope)
      return 0 if envelope.piggy? || !envelope.budget?
      [ envelope.monthly_budget_cents - spent_cents(envelope) - envelope.balance_cents, 0 ].max
    end

    def budget_state(envelope)
      return nil unless envelope.budget?
      spent = spent_cents(envelope)
      if spent > envelope.monthly_budget_cents then "over"
      elsif spent > envelope.monthly_budget_cents * 0.8 then "warn"
      end
    end

    def budget_pct(envelope)
      return 0 unless envelope.budget?
      [ spent_cents(envelope).to_f / envelope.monthly_budget_cents, 1.0 ].min
    end

    def piggy_pct
      return 0 unless piggy
      goal = piggy.goal_cents.positive? ? piggy.goal_cents : 50_000
      [ [ piggy.balance_cents.to_f / goal, 1.0 ].min, 0 ].max
    end

    def format(cents, envelope_or_code)
      code = envelope_or_code.respond_to?(:currency_code) ? envelope_or_code.currency_code : envelope_or_code
      household.format_money(cents, code)
    end

    # Consecutive local days, ending today or yesterday, with an entry or count.
    def streak_days
      @streak_days ||= begin
        tz = ActiveRecord::Base.connection.quote(household.time_zone)
        days = ActiveRecord::Base.connection.select_values(<<~SQL).map(&:to_date).to_set
          SELECT DISTINCT (occurred_at AT TIME ZONE 'UTC' AT TIME ZONE #{tz})::date FROM entries
            WHERE household_id = #{household.id.to_i} AND occurred_at > now() - interval '400 days'
          UNION
          SELECT DISTINCT (created_at AT TIME ZONE 'UTC' AT TIME ZONE #{tz})::date FROM cash_counts
            WHERE household_id = #{household.id.to_i} AND created_at > now() - interval '400 days'
        SQL
        day = household.today
        day -= 1 unless days.include?(day)
        count = 0
        while days.include?(day)
          count += 1
          day -= 1
        end
        count
      end
    end

    private
      def ordered_codes(codes)
        codes = codes.compact.uniq
        ([ home ] & codes) + (codes - [ home ]).sort
      end

      # { code => sum } for the envelopes, home first; always has home.
      def by_currency(list)
        sums = list.group_by(&:currency_code).transform_values { |es| es.sum { yield it } }
        ordered_codes([ home ] + sums.keys).index_with { sums[it].to_i }
      end
  end
end
