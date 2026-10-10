module Api
  module V1
    # Budget vs spent per envelope for a household month (?month=2026-09;
    # defaults to the current one). Months start on the household's
    # month_start_day.
    class MonthSummariesController < HouseholdController
      def show
        at = Time.current
        if params[:month].present?
          raise Api::BadRequest, "month must look like 2026-10." unless params[:month].to_s.match?(/\A\d{4}-\d{2}\z/)
          y, m = params[:month].split("-").map(&:to_i)
          at = household.zone.local(y, m, household.month_start_day) + 1.hour
        end
        snapshot = Ledger::Snapshot.new(household, at: at)
        s = Api::Serializer.new(household, snapshot: snapshot)
        envelopes = household.envelopes.where(kind: "envelope")
          .where("archived_at IS NULL OR archived_at >= ?", snapshot.range.begin).ordered
        rows = envelopes.map do |e|
          { id: e.id, name: e.name, emoji: e.emoji.presence, archived: e.archived?,
            **s.amount(:monthly_budget, e.monthly_budget_cents), **s.amount(:spent, snapshot.spent_cents(e)),
            **s.amount(:left, e.monthly_budget_cents - snapshot.spent_cents(e)), budget_state: snapshot.budget_state(e) }
        end
        render_data({
          month: s.month_range(snapshot.range),
          **s.amount(:spent, rows.sum { |r| r[:spent_cents] }),
          **s.amount(:budgeted, rows.sum { |r| r[:monthly_budget_cents] }),
          **s.amount(:cashed_in_electronic, snapshot.electronic_cents),
          **s.amount(:exchange_cost, snapshot.exchange_cost_cents),
          **s.amount(:saved, snapshot.saved_cents),
          envelopes: rows
        })
      end
    end
  end
end
