require "csv"

module Households
  # Everything a household owns, as CSV (entries with postings) and JSON.
  class Export
    def initialize(household)
      @household = household
    end

    def entries
      @entries ||= @household.entries.includes(:postings, :created_by, :spend, cash_in: :funding_source).order(:occurred_at, :id).to_a
    end

    def to_csv
      names = @household.envelopes.pluck(:id, :name).to_h
      CSV.generate do |csv|
        csv << %w[entry_id occurred_at kind recorded_by note voided_at reversal_of account amount]
        entries.each do |e|
          e.postings.sort_by(&:id).each do |p|
            account = p.account_type == "Envelope" ? "envelope:#{names[p.account_id.to_i]}" : "external:#{p.account_id}"
            csv << [ e.id, e.occurred_at.in_time_zone(@household.zone).iso8601, e.kind, e.created_by.display_name, e.note,
              e.voided_at&.iso8601, e.reversed_entry_id, account, format("%.2f", p.amount_cents / 100.0) ]
          end
        end
      end
    end

    def to_json(*)
      {
        household: @household.slice(:name, :currency_code, :currency_symbol, :time_zone, :month_start_day),
        exported_at: Time.current.iso8601,
        members: @household.memberships.includes(:user).map { |m| { first_name: m.user.display_name, role: m.role } },
        envelopes: @household.envelopes.ordered.map { |e| e.slice(:id, :name, :emoji, :color, :kind, :monthly_budget_cents, :goal_cents, :goal_name, :position, :envelope_group_id, :archived_at, :balance_cents) },
        envelope_groups: @household.envelope_groups.ordered.map { |g| g.slice(:id, :name, :position) },
        funding_sources: @household.funding_sources.map { |f| f.slice(:id, :name, :archived_at) },
        entries: entries.map do |e|
          {
            id: e.id, kind: e.kind, occurred_at: e.occurred_at.iso8601, recorded_by: e.created_by.display_name, note: e.note,
            voided_at: e.voided_at&.iso8601, reversed_entry_id: e.reversed_entry_id,
            spend: e.spend&.slice(:budget_envelope_id, :cash_envelope_id, :amount_cents, :category),
            cash_in: e.cash_in && { funding_source: e.cash_in.funding_source.name, electronic_cents: e.cash_in.electronic_cents, cash_cents: e.cash_in.cash_cents },
            postings: e.postings.map { |p| p.slice(:account_type, :account_id, :amount_cents) }
          }.compact
        end,
        cash_counts: @household.cash_counts.order(:id).map { |c| c.slice(:envelope_id, :counted_cents, :expected_cents, :reason, :entry_id, :created_at) },
        stamps: @household.stamps.pluck(:key)
      }.to_json
    end
  end
end
