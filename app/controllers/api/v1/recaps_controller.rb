module Api
  module V1
    # The month or year in review (?month=2026-09 or ?year=2026; default the
    # current month). Read-only, so no Idempotency-Key applies.
    class RecapsController < HouseholdController
      def show
        summary = Recaps::Summary.new(household, kind: kind, at: at)
        s = Api::Serializer.new(household)
        render_data({
          period: { kind: summary.kind, label: summary.short_label,
                    starts_at: summary.range.begin.iso8601, ends_at: summary.range.end.iso8601 },
          **s.amount(:cash_in, summary.cash_in_cents),
          **s.amount(:spent, summary.spent_cents),
          **s.amount(:saved, summary.saved_cents),
          **s.amount(:exchange_cost, summary.exchange_cents),
          **s.amount(:forgiven, summary.forgiven_cents),
          entries: summary.entries_count,
          top_envelopes: summary.top_envelopes.map do |top|
            { id: top.envelope.id, name: top.envelope.name, emoji: top.envelope.emoji.presence,
              **s.amount(:spent, top.spent_cents), share_pct: top.share_pct }
          end,
          stamps: summary.stamps.map do |stamp|
            { key: stamp.key, name: stamp.name, emoji: stamp.emoji, awarded_at: stamp.awarded_at.iso8601 }
          end,
          best_streak: summary.best_streak,
          piggy: summary.piggy && {
            **s.amount(:balance, summary.piggy_balance_cents),
            **s.amount(:goal, summary.piggy_goal_cents),
            progress_pct: (summary.piggy_pct * 100).round
          }
        })
      end

      private
        def kind = params[:year].present? ? :year : :month

        def at
          zone = household.zone
          if params[:year].present?
            raise Api::BadRequest, "year must look like 2026." unless params[:year].to_s.match?(/\A\d{4}\z/)
            zone.local(params[:year].to_i, 6, 1)
          elsif params[:month].present?
            raise Api::BadRequest, "month must look like 2026-10." unless params[:month].to_s.match?(/\A\d{4}-(0[1-9]|1[0-2])\z/)
            year, month = params[:month].split("-").map(&:to_i)
            zone.local(year, month, household.month_start_day) + 1.hour
          else
            Time.current
          end
        end
    end
  end
end
