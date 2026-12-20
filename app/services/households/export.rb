require "csv"

module Households
  # Everything a household owns, as CSV (entries with postings) and JSON.
  class Export
    def initialize(household)
      @household = household
    end

    def entries
      @entries ||= @household.entries.includes(:postings, :created_by, :spend, :write_off, :exchange, { reversed_entry: :write_off }, { investment_payment: { charges: :charge_type } },
        { cash_in: :funding_source }, :receipts_attachments).order(:occurred_at, :id).to_a
    end

    # AE9: once a household has used a second currency, every CSV row says its
    # currency. A single-currency household's CSV keeps its exact old shape.
    def currency_column?
      @currency_column ||= @household.postings.where.not(currency_code: @household.currency_code).exists? ||
        @household.envelopes.where.not(currency_code: @household.currency_code).exists?
    end

    def to_csv
      names = @household.envelopes.pluck(:id, :name).to_h
      CSV.generate do |csv|
        header = %w[entry_id occurred_at kind recorded_by note voided_at reversal_of account amount]
        header << "currency" if currency_column?
        csv << header
        envelope_codes = @household.envelopes.pluck(:id, :currency_code).to_h
        entries.each do |e|
          # A write-off has no postings, so it gets its own memo row: the pair it
          # forgave and the amount (negative on the undo).
          w = e.write_off || e.reversed_entry&.write_off
          if w
            account = "forgiven:#{names[w.debtor_envelope_id]} -> #{names[w.creditor_envelope_id]}"
            csv << [ e.id, e.occurred_at.in_time_zone(@household.zone).iso8601, e.kind, e.created_by.display_name, e.note,
              e.voided_at&.iso8601, e.reversed_entry_id, account, format("%.2f", (e.write_off ? w.amount_cents : -w.amount_cents) / 100.0),
              *([ envelope_codes[w.creditor_envelope_id] ] if currency_column?) ]
          end
          e.postings.sort_by(&:id).each do |p|
            account = p.account_type == "Envelope" ? "envelope:#{names[p.account_id.to_i]}" : "external:#{p.account_id}"
            csv << [ e.id, e.occurred_at.in_time_zone(@household.zone).iso8601, e.kind, e.created_by.display_name, e.note,
              e.voided_at&.iso8601, e.reversed_entry_id, account, format("%.2f", p.amount_cents / 100.0),
              *([ p.currency_code ] if currency_column?) ]
          end
        end
        loans_csv(csv)
        debts_csv(csv)
        shopping_csv(csv)
        investments_csv(csv)
      end
    end

    SHOPPING_CSV_HEADER = %w[list_id list_name list_archived_at item_id item_name quantity aisle estimate_cents
      estimate_source added_by claimed_by ticked_by ticked_at done_at entry_id].freeze

    # Shopping lists after the loans: a plan, not money, but household records
    # like any other, so a full export carries them. One row per item (a list
    # with no items gets a row of its own), with people by first name.
    def shopping_csv(csv)
      lists = @household.grocery_lists.includes(:items).order(:id).to_a
      return if lists.empty?
      csv << []
      csv << SHOPPING_CSV_HEADER
      lists.each do |list|
        rows = list.items.sort_by(&:id).map do |item|
          [ item.id, item.name, item.quantity, item.aisle, item.estimate_cents, item.estimate_source,
            item.added_by&.display_name, item.claimed_by&.display_name, item.ticked_by&.display_name,
            item.ticked_at&.iso8601, item.done_at&.iso8601, item.entry_id ]
        end
        rows = [ Array.new(SHOPPING_CSV_HEADER.size - 3) ] if rows.empty?
        rows.each { |row| csv << [ list.id, list.name, list.archived_at&.iso8601, *row ] }
      end
    end

    LOAN_CSV_HEADER = %w[loan_id kind borrower purpose status money_lent amount_paid_to_borrower interest_rate_flat_percent
      apr_percent total paid forgiven left start_on months].freeze

    # N23: a loans section after the entries (a blank line, then its own
    # header), one row per loan with the L-1 trio and the APR. The borrower
    # is a first name or "household"; nothing from anyone's pocket.
    def loans_csv(csv)
      loans = @household.loans.includes(:borrower, :events, :instalments).order(:id).to_a
      return if loans.empty?
      csv << []
      csv << LOAN_CSV_HEADER
      loans.each do |loan|
        csv << [ loan.id, loan.kind, loan.personal? ? loan.borrower.display_name : "household", loan.purpose, loan.status,
          dollars(loan.principal_cents), dollars(loan.principal_cents), percent(loan.rate_bps), percent(loan.annual_equivalent_bps),
          dollars(loan.total_cents), dollars(loan.paid_cents), dollars(loan.forgiven_cents),
          dollars(loan.active? ? loan.remaining_cents : 0), loan.start_on.iso8601, loan.months ]
      end
    end

    def dollars(cents) = format("%.2f", cents / 100.0)
    def percent(bps) = format("%.2f", bps / 100.0)

    DEBT_CSV_HEADER = %w[debt_id name kind lender status balance rate_percent minimum_payment due_day
      opened_on closed_on note].freeze

    # Debts owed outside Dura, after the loans: a blank line, then its own
    # header, one row per debt with its current figures.
    def debts_csv(csv)
      debts = @household.debts.order(:id).to_a
      return if debts.empty?
      csv << []
      csv << DEBT_CSV_HEADER
      debts.each do |debt|
        csv << [ debt.id, debt.name, debt.kind, debt.lender, debt.status, dollars(debt.balance_cents),
          percent(debt.rate_bps), dollars(debt.minimum_payment_cents), debt.due_day,
          debt.created_at.to_date.iso8601, debt.closed_at&.to_date&.iso8601, debt.note ]
      end
    end

    INVESTMENT_CSV_HEADER = %w[investment_id name payee status currency price paid_before paid costs paid_out
      monthly_payment finish_by opened_on closed_on note].freeze
    INVESTMENT_PAYMENT_CSV_HEADER = %w[entry_id investment occurred_at paid_from line kind amount voided_at].freeze

    # Investments, last: one row per investment with its totals, then one row
    # per line of every payment (what went toward it, and each cost with its
    # kind). Undone payments are listed with voided_at and are in no total.
    def investments_csv(csv)
      investments = @household.investments.order(:id).to_a
      return if investments.empty?
      csv << []
      csv << INVESTMENT_CSV_HEADER
      investments.each do |i|
        s = i.summary
        csv << [ i.id, i.name, i.payee, i.status, i.currency_code, (dollars(i.price_cents) if i.priced?), dollars(i.paid_before_cents),
          dollars(s.paid_cents), dollars(s.charges_cents), dollars(s.paid_out_cents), dollars(i.monthly_payment_cents),
          i.target_on&.iso8601, i.created_at.to_date.iso8601, i.closed_at&.to_date&.iso8601, i.note ]
      end
      payments = @household.investment_payments.includes(:investment, :envelope, :entry, charges: :charge_type).order(:entry_id).to_a
      return if payments.empty?
      csv << []
      csv << INVESTMENT_PAYMENT_CSV_HEADER
      payments.each do |pay|
        base = [ pay.entry_id, pay.investment.name, pay.entry.occurred_at.in_time_zone(@household.zone).iso8601, pay.envelope.name ]
        voided = pay.entry.voided_at&.iso8601
        csv << [ *base, "toward it", "principal", dollars(pay.principal_cents), voided ] if pay.principal_cents.positive?
        pay.charges.sort_by(&:id).each { csv << [ *base, it.charge_type.name, it.charge_type.category, dollars(it.amount_cents), voided ] }
      end
    end

    def investments
      @household.investments.order(:id).map do |i|
        s = i.summary
        i.slice(:id, :name, :payee, :status, :currency_code, :price_cents, :monthly_payment_cents, :paid_before_cents, :target_on,
          :envelope_id, :note, :closed_at, :created_at).merge(created_by: i.created_by.display_name,
          paid_cents: s.paid_cents, charges_cents: s.charges_cents, paid_out_cents: s.paid_out_cents)
      end
    end

    def to_json(*)
      {
        household: @household.slice(:name, :currency_code, :currency_symbol, :time_zone, :month_start_day),
        exported_at: Time.current.iso8601,
        members: @household.memberships.includes(:user).map { |m| { first_name: m.user.display_name, role: m.role } },
        envelopes: @household.envelopes.ordered.map { |e| e.slice(:id, :name, :emoji, :color, :kind, :monthly_budget_cents, :goal_cents, :goal_name, :goal_due_on, :goal_set_on, :position, :envelope_group_id, :archived_at, :balance_cents, :currency_code) },
        envelope_groups: @household.envelope_groups.ordered.map { |g| g.slice(:id, :name, :position) },
        funding_sources: @household.funding_sources.map { |f| f.slice(:id, :name, :archived_at, :currency_code) },
        entries: entries.map do |e|
          {
            id: e.id, kind: e.kind, occurred_at: e.occurred_at.iso8601, recorded_by: e.created_by.display_name, note: e.note,
            voided_at: e.voided_at&.iso8601, reversed_entry_id: e.reversed_entry_id,
            spend: e.spend&.slice(:budget_envelope_id, :cash_envelope_id, :amount_cents, :category),
            write_off: e.write_off&.slice(:debtor_envelope_id, :creditor_envelope_id, :amount_cents),
            cash_in: e.cash_in && { funding_source: e.cash_in.funding_source.name, electronic_cents: e.cash_in.electronic_cents, cash_cents: e.cash_in.cash_cents,
                                    currency_code: e.cash_in.currency_code, electronic_currency_code: e.cash_in.electronic_currency_code },
            exchange: e.exchange&.slice(:from_envelope_id, :to_envelope_id, :from_cents, :to_cents, :from_currency_code, :to_currency_code, :fee_cents),
            investment: e.investment_payment && e.investment_payment.slice(:investment_id, :envelope_id, :principal_cents, :charges_cents, :currency_code)
              .merge(charges: e.investment_payment.charges.map { { name: it.charge_type.name, category: it.charge_type.category, amount_cents: it.amount_cents } }),
            postings: e.postings.map { |p| p.slice(:account_type, :account_id, :amount_cents, :currency_code) },
            # How many receipt files the entry carries (the files themselves aren't in the export).
            receipt_files: e.receipts_attachments.size.nonzero?
          }.compact
        end,
        cash_counts: @household.cash_counts.order(:id).map { |c| c.slice(:envelope_id, :counted_cents, :expected_cents, :reason, :entry_id, :created_at) },
        stamps: @household.stamps.pluck(:key),
        loans: loans,
        debts: debts,
        debt_plan: @household.debt_plan&.slice(:strategy, :extra_cents),
        investments: investments,
        charge_types: @household.charge_types.ordered.map { it.slice(:id, :name, :category, :archived_at) },
        grocery_lists: grocery_lists,
        # What the household buys: its catalogue (with names merged into each
        # product) and every bought line, tied to its spend by entry_id.
        products: @household.products.includes(:aliases).order(:id).map do |product|
          product.slice(:id, :name, :aisle, :necessity).merge(merged_names: product.aliases.map(&:key).sort.presence).compact
        end,
        purchase_lines: @household.purchase_lines.order(:id).map do |line|
          line.slice(:product_id, :entry_id, :receipt_scan_id, :source, :name, :merchant, :purchased_on,
            :size, :amount_cents, :currency_code, :estimated).merge(quantity: line.quantity&.to_f)
        end
      }.to_json
    end

    # Shopping lists with their items: the plan, who added, claimed or ticked
    # each thing, and the spend an item became (entry_id) once the shop was
    # finished. People by first name, like the rest of the export.
    def grocery_lists
      @household.grocery_lists.includes(:envelope, items: [ :added_by, :claimed_by, :ticked_by ]).order(:id).map do |list|
        {
          id: list.id, name: list.name, envelope_id: list.envelope_id, envelope_name: list.envelope&.name,
          archived_at: list.archived_at&.iso8601, created_at: list.created_at.iso8601,
          items: list.items.sort_by(&:id).map do |item|
            {
              id: item.id, name: item.name, quantity: item.quantity, aisle: item.aisle,
              estimate_cents: item.estimate_cents, estimate_source: item.estimate_source,
              added_by: item.added_by&.display_name, claimed_by: item.claimed_by&.display_name,
              claimed_at: item.claimed_at&.iso8601, ticked_by: item.ticked_by&.display_name,
              ticked_at: item.ticked_at&.iso8601, receipt_scan_id: item.receipt_scan_id,
              done_at: item.done_at&.iso8601, entry_id: item.entry_id, created_at: item.created_at.iso8601
            }
          end
        }
      end
    end

    # L-1 (N6): money lent, amount paid to the borrower and the flat rate,
    # together, with the annual equivalent (L-3). Members' first names only;
    # nothing from anyone's pocket.
    def loans
      @household.loans.includes(:requested_by, :borrower, :events, :instalments).order(:id).map do |loan|
        {
          id: loan.id, kind: loan.kind, status: loan.status, purpose: loan.purpose,
          borrower: loan.borrower_name, requested_by: loan.requested_by.display_name,
          money_lent: format("%.2f", loan.principal_cents / 100.0),
          amount_paid_to_borrower: format("%.2f", loan.principal_cents / 100.0),
          interest_rate_flat_percent: format("%.2f", loan.rate_bps / 100.0),
          annual_equivalent_percent: format("%.2f", loan.annual_equivalent_bps / 100.0),
          total: format("%.2f", loan.total_cents / 100.0), months: loan.months,
          paid: format("%.2f", loan.paid_cents / 100.0), forgiven: format("%.2f", loan.forgiven_cents / 100.0),
          schedule: loan.schedule.rows.map { |r| { position: r.position, due_on: r.due_on.iso8601, amount: format("%.2f", r.amount_cents / 100.0) } },
          history: loan.events.map { |e| { at: e.created_at.iso8601, kind: e.kind, by: e.actor.display_name, summary: e.summary, note: e.note }.compact }
        }
      end
    end

    # Debts owed outside Dura with their history, and the planner's saved
    # choices. A record of what was agreed, not money.
    def debts
      @household.debts.includes(:created_by, events: :actor).order(:id).map do |debt|
        {
          id: debt.id, name: debt.name, kind: debt.kind, lender: debt.lender, status: debt.status,
          balance_cents: debt.balance_cents, rate_bps: debt.rate_bps,
          minimum_payment_cents: debt.minimum_payment_cents, due_day: debt.due_day, note: debt.note,
          created_by: debt.created_by.display_name, created_at: debt.created_at.iso8601,
          closed_at: debt.closed_at&.iso8601,
          history: debt.events.map do |event|
            { at: event.created_at.iso8601, kind: event.kind, by: event.actor.display_name,
              occurred_on: event.occurred_on.iso8601, amount_cents: event.amount_cents,
              balance_after_cents: event.balance_after_cents, note: event.note, entry_id: event.entry_id }
          end
        }
      end
    end
  end
end
