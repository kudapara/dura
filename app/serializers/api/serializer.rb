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

    # code: the currency the amount is in (multi-currency); the household's
    # home currency when nil, exactly as before.
    def money(cents, code = nil)
      household.format_money(cents, code)
    end

    # { balance_cents: 5050, balance: "$50.50" }. Objects that carry money
    # also carry its currency_code (D10: additive, nothing changes meaning).
    def amount(name, cents, code = nil)
      { "#{name}_cents": cents, name => cents.nil? ? nil : money(cents, code) }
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
          **amount(:spent_this_month, snapshot.spent_by_currency[snapshot.home].to_i),
          **amount(:exchange_cost_this_month, snapshot.exchange_cost_cents),
          **amount(:saved_this_month, snapshot.saved_cents),
          # N2: what open loans still owe the piggy. Not part of piggy (cash).
          **amount(:lent_out, household.loans? ? snapshot.lent_out_cents : 0)
        },
        # The totals above are in the home currency. by_currency has one row
        # per currency held (just the home one for most households), and
        # approximate_home_total is a display-only "≈" figure (null when
        # there is one currency or a currency has no rate yet).
        totals_by_currency: totals_by_currency,
        approximate_home_total: approximate_home_total(snapshot.cash_by_currency),
        loan_repayments_due: loan_repayments_due(membership.user),
        envelopes: snapshot.envelopes.map { |e| envelope(e) },
        envelope_totals_by_member: envelope_totals_by_member,
        groups: envelope_groups,
        ious: ious,
        receipts_to_check: household.receipt_scans.to_check.count,
        streak_days: snapshot.streak_days
      )
    end

    def totals_by_currency
      cash, spent, cost = snapshot.cash_by_currency, snapshot.spent_by_currency, snapshot.exchange_cost_by_currency
      (snapshot.currency_codes | cash.keys).map do |code|
        { currency_code: code, **amount(:cash_in_envelopes, cash[code].to_i, code), **amount(:spent_this_month, spent[code].to_i, code),
          **amount(:exchange_cost_this_month, cost[code].to_i, code) }
      end
    end

    def approximate_home_total(amounts)
      approx = snapshot.approx_home(amounts) or return nil
      { currency_code: household.currency_code, **amount(:amount, approx.cents), text: approx.text,
        missing_rates: approx.missing,
        rates: approx.rates.map do |code, r|
          { currency_code: code, per_home_unit: r.rate.inverse.per_major_text, set_on: r.on.iso8601 }
        end }
    end

    def month_range(range)
      { starts_at: range.begin.iso8601, ends_at: range.end.iso8601, label: range.begin.strftime("%Y-%m") }
    end

    def envelope(e)
      data = {
        id: e.id, name: e.name, emoji: e.emoji.presence, kind: e.kind, color: e.color, position: e.position,
        group_id: e.envelope_group_id, owner_id: e.owner_id, owner_name: e.owner&.display_name, archived: e.archived?,
        currency_code: e.currency_code, **amount(:balance, e.balance_cents, e.currency_code)
      }
      data.merge!(goal(e)) if e.piggy? || e.goal?
      unless e.piggy?
        data.merge!(
          **amount(:monthly_budget, e.monthly_budget_cents, e.currency_code),
          **amount(:spent_this_month, snapshot.spent_cents(e), e.currency_code),
          **amount(:needs, snapshot.need_cents(e), e.currency_code),
          budget_state: snapshot.budget_state(e)
        )
      end
      data
    end

    # A savings goal (one per envelope). goal and goal_name keep their old
    # place; the rest is the progress the app shows: percent, what is left,
    # the monthly amount to land on the date, and ahead/behind. Then the
    # finish month at the current pace and who put in what
    # (Goals::Contributions; null unless more than one person could have).
    def goal(e)
      progress = Goals::Progress.new(e)
      contributions = Goals::Contributions.new(e)
      {
        goal_name: e.goal_name, goal_due_on: e.goal_due_on&.iso8601,
        goal_percent: progress.percent, goal_state: progress.state&.to_s,
        **amount(:goal, e.goal_cents, e.currency_code),
        **amount(:goal_saved, progress.saved_cents, e.currency_code),
        **amount(:goal_remaining, progress.remaining_cents, e.currency_code),
        **amount(:goal_monthly, progress.monthly_cents, e.currency_code),
        goal_set_on: e.goal_set_on&.iso8601,
        goal_projected_month: contributions.projected_month&.strftime("%Y-%m"),
        goal_contributions: contributions.breakdown? ? goal_contributions(contributions) : nil
      }
    end

    def goal_contributions(c)
      {
        counted_since: c.counted_since&.iso8601,
        members: c.members.map do |m|
          { member_id: m.user_id, first_name: m.name, current_member: m.current, color: m.hex, **amount(:amount, m.cents) }
        end,
        **amount(:already_there, c.already_there_cents),
        **amount(:spent, c.spent_cents),
        **amount(:other, c.other_cents)
      }
    end

    def ious
      snapshot.ious.map { |i| iou(i) }
    end

    def iou(i)
      debtor, creditor = snapshot.envelope(i.debtor_id), snapshot.envelope(i.creditor_id)
      code = creditor&.currency_code
      {
        debtor_envelope_id: i.debtor_id, debtor_envelope_name: debtor&.name,
        creditor_envelope_id: i.creditor_id, creditor_envelope_name: creditor&.name,
        currency_code: code || household.currency_code, **amount(:amount, i.amount_cents, code),
        summary: "#{debtor&.name} owes #{creditor&.name} #{money(i.amount_cents, code)}"
      }
    end

    # A named section of the table (BRIEF R5). envelope_ids are its active
    # envelopes in table order; cash is what they hold between them.
    def envelope_group(g)
      inside = snapshot.spendable.select { |e| e.envelope_group_id == g.id }
      home = inside.select { it.currency_code == household.currency_code }
      data = { id: g.id, name: g.name, position: g.position, envelope_ids: inside.map(&:id), envelope_count: inside.size,
        **amount(:cash, home.sum(&:balance_cents)) }
      # cash is the home currency's; other currencies are listed, never added.
      others = (inside - home).group_by(&:currency_code)
      data[:cash_by_currency] = others.map { |code, es| { currency_code: code, **amount(:cash, es.sum(&:balance_cents), code) } } if others.any?
      data
    end

    def envelope_groups
      household.envelope_groups.ordered.map { |g| envelope_group(g) }
    end

    # The whole arrangement: groups in order, then the envelopes in no group.
    def arrangement
      { groups: envelope_groups, ungrouped_envelope_ids: snapshot.spendable.reject(&:envelope_group_id).map(&:id) }
    end

    # --- Bills (the plan, not money) -----------------------------------------

    # --- Per person ----------------------------------------------------------
    # Only first names and ids of this household's members (never emails).

    def members = snapshot.members
    def member_ids = snapshot.member_ids
    def member_name(id) = members.find { it.id == id }&.display_name

    # Cash held, budget and spent this month for the envelopes each member
    # keeps (Envelope#owner), then everyone's (owner null). A label, not a
    # privacy line: every member sees every envelope.
    def envelope_totals_by_member
      rows = members.map { |m| { user_id: m.id, first_name: m.display_name, **envelope_totals(snapshot.envelope_totals_for(m.id)) } }
      everyone = snapshot.envelope_totals(snapshot.spendable.select { it.owner_id.nil? })
      rows << { user_id: nil, first_name: nil, everyone: true, **envelope_totals(everyone) }
    end

    def envelope_totals(t)
      { **amount(:cash, t.cash_cents), **amount(:monthly_budget, t.budget_cents), **amount(:spent_this_month, t.spent_cents) }
    end

    # One member's month on the Bills page (Bills::Month#figures_for): the
    # plain figures are the home currency's, never a sum across currencies.
    def bill_figures(month, user_id)
      f = month.figures_for(user_id)
      { user_id: user_id, first_name: member_name(user_id), currency_code: month.home, **amount(:committed, f.committed_cents),
        **amount(:paid, f.paid_cents), **amount(:still_due, f.still_due_cents) }
    end

    # Who pays a bill: split, and each responsible member's share of its amount.
    def bill(b)
      {
        id: b.id, name: b.name, envelope_id: b.envelope_id, envelope_name: b.envelope&.name,
        repeat: b.repeat, due_on: b.due_on.iso8601, archived: b.archived?, note: b.note,
        currency_code: b.currency_code, **amount(:amount, b.amount_cents, b.currency_code),
        split: b.split,
        responsible: b.shares_for(b.amount_cents, member_ids).map { |id, cents| { user_id: id, first_name: member_name(id), **amount(:share, cents) } }
      }
    end

    def bills(list) = list.map { |b| bill(b) }

    # One due date. paid/remaining come from live payments only, so an undone
    # spend shows as unpaid again.
    #
    # shares: each responsible member's part and what they still owe on it
    # (Bills::Month.person_split). paid_by on a payment is whoever recorded
    # the spend, whoever's bill it is.
    def bill_occurrence(o)
      split = Bills::Month.person_split(o, member_ids)
      {
        id: o.id, bill_id: o.bill_id, bill_name: o.bill.name, due_on: o.due_on.iso8601,
        state: o.state, overdue: o.overdue?, skipped: o.skipped?, currency_code: code = o.bill.currency_code,
        **amount(:amount, o.amount_cents, code), **amount(:paid, o.paid_cents, code), **amount(:remaining, o.remaining_cents, code),
        shares: split.shares.map { |id, cents| { user_id: id, first_name: member_name(id), **amount(:share, cents), **amount(:still_due, split.owed[id].to_i) } },
        payments: o.payments.map do |p|
          { entry_id: p.entry_id, **amount(:amount, p.amount_cents, code), undone: p.entry.voided?,
            paid_by: { id: p.entry.created_by_id, first_name: p.entry.created_by.display_name } }
        end
      }
    end

    def bill_occurrences(list) = list.map { |o| bill_occurrence(o) }

    # --- Debts owed outside Dura (records, not money) ------------------------

    def debt(d, detail: false)
      data = {
        id: d.id, name: d.name, kind: d.kind, kind_label: d.kind_label, lender: d.lender, status: d.status,
        **amount(:balance, d.balance_cents), annual_rate: Loan.format_rate(d.rate_bps), annual_rate_bps: d.rate_bps,
        **amount(:minimum_payment, d.minimum_payment_cents), due_day: d.due_day, note: d.note,
        **amount(:monthly_interest, d.monthly_interest_cents),
        closed_at: d.closed_at&.iso8601, created_at: d.created_at.iso8601
      }
      return data unless detail
      data.merge(history: d.events.includes(:actor, :household).map { |e| debt_event(e) })
    end

    def debt_event(e)
      { id: e.id, kind: e.kind, on: e.occurred_on.iso8601, by: person(e.actor), **amount(:amount, e.amount_cents),
        **amount(:balance_after, e.balance_after_cents), summary: e.summary, note: e.note, entry_id: e.entry_id }
    end

    # --- Investments (records fed by ledger entries) --------------------------

    # One product's figures (Catalogue::ProductStats). With a range, times and
    # spent are for that range; gap, usual price and monthly are always from
    # the whole history.
    def product(stats, range: nil)
      code = stats.currency_code
      {
        id: stats.product.id, name: stats.product.name, aisle: stats.product.aisle, currency_code: code,
        times: stats.times_in(range), rhythm: stats.rhythm, gap_days: stats.gap_days,
        last_on: stats.last_on&.iso8601, due_on: stats.due_on&.iso8601,
        necessity: stats.necessity, necessity_suggested: stats.necessity ? stats.necessity_suggested? : nil,
        **amount(:spent, stats.total_cents(range), code), **amount(:usual, stats.typical_cents, code),
        **amount(:monthly, stats.monthly_cents, code)
      }
    end

    def product_detail(record, rows)
      stats = rows.find { it.currency_code == @household.currency_code } || rows.first
      base = stats ? product(stats) : { id: record.id, name: record.name, aisle: record.aisle, times: 0 }
      base.merge(
        price_change: stats&.price_change, basis_size: stats&.basis_size,
        shops: stats ? stats.shops.map { |shop| { merchant: shop.merchant, times: shop.times, **amount(:unit, shop.unit_cents, stats.currency_code) } } : [],
        purchases: record.purchase_lines.includes(:entry).order(purchased_on: :desc, id: :desc).limit(100).map { purchase_line(it) }
      )
    end

    def purchase_line(line)
      {
        id: line.id, product_id: line.product_id, product_name: line.product.name, entry_id: line.entry_id, name: line.name,
        merchant: line.merchant, purchased_on: line.purchased_on.iso8601, quantity: line.quantity&.to_f, size: line.size,
        source: line.source, estimated: line.estimated, undone: !line.entry.reversible?,
        **amount(:amount, line.amount_cents, line.currency_code)
      }
    end

    # How much of the spend in a period is itemised: what the advice rests on.
    def coverage(cover)
      { share: cover.share&.round(3), **amount(:itemised, cover.itemised_cents), **amount(:spent, cover.spent_cents) }
    end

    # Every figure comes from the payments not yet undone (Investments::Summary).
    # paid: toward it. charges: the extra costs. paid_out: both. full_cost:
    # the price plus the costs so far (what it will have cost in all).
    def investment(i, detail: false)
      s = i.summary
      code = i.currency_code
      data = {
        id: i.id, name: i.name, payee: i.payee, status: i.status, currency_code: code, note: i.note,
        envelope_id: i.envelope_id, envelope_name: envelope_name(i.envelope_id),
        priced: s.priced?, paid_up: s.paid_up?, percent: s.priced? ? s.percent : nil,
        **amount(:price, (i.price_cents if s.priced?), code), **amount(:monthly_payment, i.monthly_payment_cents, code),
        **amount(:paid_before, i.paid_before_cents, code), target_on: i.target_on&.iso8601,
        **amount(:paid, s.paid_cents, code), **amount(:remaining, (s.remaining_cents if s.priced?), code),
        **amount(:charges, s.charges_cents, code), **amount(:paid_out, s.paid_out_cents, code),
        **amount(:full_cost, s.full_cost_cents, code), **amount(:this_month, s.this_month_cents, code),
        **amount(:monthly_needed, s.monthly_needed_cents, code), payments_to_go: s.payments_to_go,
        projected_on: s.projected_on&.iso8601, on_track: s.on_track?,
        closed_at: i.closed_at&.iso8601, created_at: i.created_at.iso8601
      }
      return data unless detail
      data.merge(
        charges_by_type: s.charges_by_type.map { { **charge_type(it.charge_type), **amount(:amount, it.amount_cents, code) } },
        charges_by_category: s.charges_by_category.map { |category, cents| { category: category, **amount(:amount, cents, code) } },
        by_member: s.by_member.map { { **person(it.user), **amount(:amount, it.amount_cents, code) } },
        payments: s.payments.map { investment_payment(it).merge(entry_id: it.entry_id, on: it.entry.occurred_at.in_time_zone(household.zone).to_date.iso8601,
          by: person(it.entry.attributed_to || it.entry.created_by), note: it.entry.note) }
      )
    end

    # The detail of an "investment" entry.
    def investment_payment(pay)
      code = pay.currency_code
      {
        investment_id: pay.investment_id, investment_name: pay.investment.name,
        paid_from_envelope_id: pay.envelope_id, paid_from_envelope_name: envelope_name(pay.envelope_id), currency_code: code,
        **amount(:amount, pay.principal_cents, code), **amount(:charges, pay.charges_cents, code), **amount(:total, pay.total_cents, code),
        charge_lines: pay.charges.map { { **charge_type(it.charge_type), **amount(:amount, it.amount_cents, code) } }
      }
    end

    def charge_type(t)
      { charge_type_id: t.id, name: t.name, category: t.category, archived: t.archived? }
    end

    # The payoff plan (Debts::Overview + Debts::Plan): estimates, never money.
    def debt_plan(overview)
      plan = overview.plan
      {
        strategy: overview.strategy, **amount(:extra, overview.extra_cents),
        **amount(:total_owed, overview.total_owed_cents), **amount(:monthly_budget, plan.monthly_budget_cents),
        starts_on: plan.start_on.iso8601, months: plan.months, debt_free_on: plan.debt_free_on&.iso8601,
        capped: plan.capped?, max_months: plan.max_months, **amount(:interest, plan.interest_cents),
        minimums_only: { months: plan.baseline_months, **amount(:interest, plan.baseline_interest_cents) },
        months_sooner: plan.months_sooner, **amount(:interest_saved, plan.interest_saved_cents),
        debts: plan.rows.map { |r| debt_plan_row(r) }
      }
    end

    def debt_plan_row(r)
      item = r.item
      {
        source: item.source.to_s, id: item.record&.id, name: item.name, position: r.position,
        **amount(:balance, item.balance_cents), annual_rate_bps: item.flat? ? nil : item.annual_rate_bps,
        flat_interest: item.flat?, **amount(:monthly_payment, item.first_payment_cents),
        payoff_month: r.payoff_month, payoff_on: r.payoff_on&.iso8601, **amount(:interest, r.interest_cents),
        never_pays_off: r.stuck?, **amount(:monthly_interest, r.first_interest_cents)
      }
    end

    # --- Expected income (the plan, not money) -------------------------------

    def expected_income(e)
      {
        id: e.id, name: e.name, funding_source_id: e.funding_source_id, funding_source_name: e.funding_source.name,
        repeat: e.repeat, expected_on: e.expected_on.iso8601, archived: e.archived?, note: e.note,
        currency_code: e.currency_code, **amount(:amount, e.amount_cents, e.currency_code)
      }
    end

    def expected_incomes(list) = list.map { |e| expected_income(e) }

    # One expected date. received comes from the linked cash-in, so an undone
    # cash-in shows as not received again.
    def expected_income_occurrence(o)
      {
        id: o.id, expected_income_id: o.expected_income_id, expected_income_name: o.expected_income.name,
        expected_on: o.expected_on.iso8601, received: o.received?, overdue: o.overdue?,
        received_entry_id: o.received? ? o.received_entry_id : nil,
        currency_code: o.expected_income.currency_code, **amount(:amount, o.amount_cents, o.expected_income.currency_code)
      }
    end

    def expected_income_occurrences(list) = list.map { |o| expected_income_occurrence(o) }

    # The month as a plan: expected income against bills still due.
    def plan(month)
      {
        month: { starts_on: month.month_dates.begin.iso8601, ends_on: month.month_dates.end.iso8601 },
        expected_income: {
          **amount(:expected, month.expected_cents), **amount(:received, month.received_cents),
          **amount(:still_expected, month.still_expected_cents)
        },
        bills: { **amount(:committed, month.bills_committed_cents), **amount(:still_due, month.bills_due_cents) },
        **amount(:left_after_commitments, month.left_after_commitments_cents),
        plan_not_balance: true,
        warnings: month.warnings,
        # The figures above are the home currency's; one row per currency.
        by_currency: month.by_currency.map do |code, t|
          { currency_code: code, **amount(:expected, t[:expected], code), **amount(:received, t[:received], code),
            **amount(:still_expected, t[:still_expected], code), **amount(:bills_still_due, t[:bills_due], code),
            **amount(:left_after_commitments, t[:left_after_commitments], code) }
        end
      }
    end

    def payday(plan)
      {
        payday_on: plan[:payday_on].iso8601,
        **amount(:allocated, plan[:allocated_cents]),
        **amount(:unallocated, plan[:unallocated_cents]),
        lines: plan[:lines].map do |l|
          { envelope_id: l.envelope_id, envelope_name: l.name, reason: l.reason, **amount(:amount, l.amount_cents) }
        end
      }
    end

    def funding_source(f)
      { id: f.id, name: f.name, archived: f.archived_at.present?, currency_code: f.currency_code }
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
        attributed_to: e.attributed_to && person(e.attributed_to),
        undone: e.voided?, reversal_of_entry_id: e.reversed_entry_id,
        has_receipt: e.receipts.attached?, receipt_count: e.receipts.size,
        postings: e.postings.sort_by(&:id).map { |p| posting(p) }
      }
      if (spend = source.spend)
        data[:spend] = {
          budget_envelope_id: spend.budget_envelope_id, budget_envelope_name: envelope_name(spend.budget_envelope_id),
          paid_from_envelope_id: spend.cash_envelope_id, paid_from_envelope_name: envelope_name(spend.cash_envelope_id),
          borrowed: spend.borrowed?, category: spend.category, receipt_scan_id: spend.receipt_scan_id,
          currency_code: e.postings.first&.currency_code || household.currency_code,
          **amount(:amount, spend.amount_cents, e.postings.first&.currency_code)
        }
      end
      if (ci = source.cash_in)
        data[:cash_in] = {
          funding_source_id: ci.funding_source_id, funding_source_name: ci.funding_source.name,
          currency_code: ci.currency_code, electronic_currency_code: ci.electronic_currency_code,
          **amount(:electronic, ci.electronic_cents, ci.electronic_currency_code), **amount(:cash, ci.cash_cents, ci.currency_code),
          **amount(:exchange_cost, ci.exchange_cost_cents, ci.currency_code)
        }
      end
      if (x = source.exchange)
        data[:exchange] = exchange(x)
      end
      if (pay = source.investment_payment)
        data[:investment] = investment_payment(pay)
      end
      data
    end

    def posting(p)
      if p.account_type == "Envelope"
        { account: "envelope", envelope_id: p.envelope_id, envelope_name: envelope_name(p.envelope_id),
          currency_code: p.currency_code, **amount(:amount, p.amount_cents, p.currency_code) }
      else
        { account: "external", external: p.account_id, currency_code: p.currency_code, **amount(:amount, p.amount_cents, p.currency_code) }
      end
    end

    # The detail of an exchange entry: both amounts, both currencies, and the
    # rate they make (derived, exact; shown to four decimals at most).
    def exchange(x)
      rate = x.rate
      {
        from_envelope_id: x.from_envelope_id, from_envelope_name: envelope_name(x.from_envelope_id),
        to_envelope_id: x.to_envelope_id, to_envelope_name: envelope_name(x.to_envelope_id),
        from_currency_code: x.from_currency_code, to_currency_code: x.to_currency_code,
        **amount(:from_amount, x.from_cents, x.from_currency_code), **amount(:to_amount, x.to_cents, x.to_currency_code),
        **amount(:fee, x.fee_cents, x.from_currency_code),
        rate: rate.per_major_text, inverse_rate: rate.inverse.per_major_text, rate_text: rate.describe
      }
    end

    def cash_count(c)
      {
        id: c.id, envelope_id: c.envelope_id, envelope_name: envelope_name(c.envelope_id), matched: c.matched?,
        currency_code: c.envelope.currency_code,
        **amount(:counted, c.counted_cents, c.envelope.currency_code), **amount(:expected, c.expected_cents, c.envelope.currency_code),
        **amount(:difference, c.difference_cents, c.envelope.currency_code), reason: c.reason, entry_id: c.entry_id
      }
    end

    def receipt_scan(s)
      {
        id: s.id, status: s.status, source: s.source, merchant: s.merchant, purchased_on: s.purchased_on&.iso8601,
        **amount(:total, s.total_cents), **amount(:lines_total, s.items_total_cents), error: s.error,
        created_at: s.created_at.iso8601, confirmed_at: s.confirmed_at&.iso8601, page_count: s.page_count,
        lines: s.items.map do |i|
          { name: i.name, **amount(:amount, i.amount_cents), envelope_id: i.envelope_id, envelope_name: envelope_name(i.envelope_id) }
        end,
        allocation: s.allocation.map { |id, cents| { envelope_id: id, envelope_name: envelope_name(id), **amount(:amount, cents) } },
        entry_ids: s.spends.map(&:entry_id)
      }
    end

    # A loan from the piggy (tmp/BRIEF.md N13). Every member of the household
    # sees every loan, its plan and its history (N7), but never anything from
    # the borrower's private pocket: no pocket id, pocket entry or balance.
    # money_lent, amount_paid_to_borrower and interest_rate_flat always come
    # together (L-1), with the annual equivalent next to them (L-3: the APR of the plan, N21).
    # `you_can` says what the token's user may do with it right now.
    def loan(l, viewer:, detail: false)
      d = l.disclosure
      data = {
        id: l.id, kind: l.kind, status: l.status, behind: l.behind?, purpose: l.purpose, label: l.label,
        borrower: l.personal? ? person(l.borrower) : nil, borrower_name: l.borrower_name,
        requested_by: person(l.requested_by),
        destination_envelope_id: l.destination_envelope_id, destination_envelope_name: l.joint? ? l.destination_envelope&.name : nil,
        **amount(:money_lent, d[:money_lent_cents]), **amount(:amount_paid_to_borrower, d[:amount_paid_to_borrower_cents]),
        interest_rate_flat: Loan.format_rate(l.rate_bps), interest_rate_flat_bps: l.rate_bps,
        annual_equivalent: Loan.format_rate(d[:annual_equivalent_bps]), annual_equivalent_bps: d[:annual_equivalent_bps],
        high_annual_rate: d[:high_annual_rate],
        **amount(:interest, l.interest_cents), **amount(:total, l.total_cents), months: l.months,
        start_on: l.start_on.iso8601
      }
      if l.active?
        data.merge!(**amount(:paid, l.paid_cents), **amount(:forgiven, l.forgiven_cents),
          **amount(:remaining, l.remaining_cents), **amount(:due_now, l.open? ? l.schedule.due_cents : 0),
          next_due: (row = l.open? && l.next_due) ? instalment(row) : nil)
        data.merge!(**amount(:interest_paid, l.interest_paid_cents)) if l.closed?
      end
      data.merge!(
        decided_by: l.decided_by && person(l.decided_by), decided_at: l.decided_at&.iso8601, decision_note: l.decision_note,
        created_at: l.created_at.iso8601, disbursed_at: l.disbursed_at&.iso8601, closed_at: l.closed_at&.iso8601,
        cancelled_at: l.cancelled_at&.iso8601,
        you_can: {
          approve: l.approver?(viewer), decline: l.approver?(viewer),
          cancel: l.pending? && l.requested_by_id == viewer.id,
          repay: l.repayer?(viewer), forgive: l.forgiver?(viewer), skip: l.open?, reschedule: l.open?
        }
      )
      return data unless detail

      data.merge(
        schedule: l.active? ? l.schedule.rows.map { |r| instalment(r) } : [],
        history: l.events.map { |e| loan_event(e) }
      )
    end

    def instalment(r)
      { position: r.position, due_on: r.due_on.iso8601, **amount(:amount, r.amount_cents),
        **amount(:paid, r.paid_cents), **amount(:forgiven, r.forgiven_cents), **amount(:outstanding, r.outstanding_cents) }
    end

    # entry_id is the household's entry (undo a repayment with
    # POST /entries/:id/reverse); the pocket's half is never shown.
    def loan_event(e)
      { id: e.id, kind: e.kind, at: e.created_at.iso8601, by: person(e.actor), **amount(:amount, e.amount_cents),
        summary: e.summary, note: e.note, entry_id: e.entry_id }
    end

    # N3: what a cash-in into this book (by `user`) can repay now.
    def loan_repayments_due(user)
      Loans::CashIn.rows(household, user).map do |row|
        { loan_id: row.loan.id, label: row.loan.label, household_id: row.loan.household_id, **amount(:due, row.due_cents) }
      end
    end

    def token(session, plain: nil)
      {
        id: session.id, name: session.name, created_at: session.created_at.iso8601,
        last_used_at: session.last_used_at&.iso8601, token: plain
      }.compact
    end

    private
      def person(user) = { id: user.id, first_name: user.display_name }

      def envelope_name(id)
        return nil if id.nil?
        snapshot.envelope(id)&.name
      end

      def summary(e)
        source = e.reversal? ? e.reversed_entry : e
        name = ->(id) { envelope_name(id.to_i) || "?" }
        text = case source.kind
        when "cash_in"
          "Cashed in #{money(source.cash_in.cash_cents, source.cash_in.currency_code)} from #{source.cash_in.funding_source.name}"
        when "spend"
          sp = source.spend
          base = "Spent #{money(sp.amount_cents, source.postings.first&.currency_code)} from #{name.(sp.budget_envelope_id)}"
          base += " (paid with #{name.(sp.cash_envelope_id)} cash)" if sp.borrowed?
          base += ": #{source.note}" if source.note.present?
          base
        when "adjustment"
          p = source.envelope_postings.first
          "Count adjustment on #{name.(p&.account_id)}: #{p && p.amount_cents.positive? ? "+" : "-"}#{money(p&.amount_cents.to_i.abs, p&.currency_code)}"
        when "loan"
          "#{source.note.presence || "Piggy loan"} (#{money(source.envelope_postings.map(&:amount_cents).max_by(&:abs).to_i.abs, source.envelope_postings.first&.currency_code)})"
        when "write_off"
          w = source.write_off
          "Forgave #{money(w&.amount_cents.to_i, snapshot.envelope(w&.creditor_envelope_id)&.currency_code)} of #{name.(w&.debtor_envelope_id)}'s debt to #{name.(w&.creditor_envelope_id)}"
        when "investment"
          pay = source.investment_payment
          base = "Paid #{money(pay.total_cents, pay.currency_code)} into #{pay.investment.name} from #{name.(pay.envelope_id)}"
          base += " (#{money(pay.principal_cents, pay.currency_code)} toward it, #{money(pay.charges_cents, pay.currency_code)} costs)" if pay.charges_cents.positive?
          base
        when "exchange"
          x = source.exchange
          "#{x.summary(household)} (#{name.(x.from_envelope_id)} to #{name.(x.to_envelope_id)}, #{x.rate.describe})"
        else
          from = source.envelope_postings.find { |p| p.amount_cents.negative? }
          to = source.envelope_postings.find { |p| p.amount_cents.positive? }
          verb = source.kind == "settle" ? "Squared up" : "Moved"
          "#{verb} #{money(to&.amount_cents.to_i, to&.currency_code)} from #{name.(from&.account_id)} to #{name.(to&.account_id)}"
        end
        e.reversal? ? "Undo: #{text}" : text
      end
  end
end
