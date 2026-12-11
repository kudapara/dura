class MonthSummariesController < ApplicationController
  def show
    zone = Current.household.zone
    at = if params[:month].to_s.match?(/\A\d{4}-\d{2}\z/)
      y, m = params[:month].split("-").map(&:to_i)
      zone.local(y, m, Current.household.month_start_day) + 1.hour
    else
      Time.current
    end
    @snapshot = Ledger::Snapshot.new(Current.household, at: at)
    @plan = Planning::Month.new(Current.household, at: at).prepare!
    @envelopes = Current.household.envelopes.where(kind: "envelope")
      .where("archived_at IS NULL OR archived_at >= ?", @snapshot.range.begin).ordered
    @prev = (@snapshot.range.begin - 1.day).strftime("%Y-%m")
    @next = @snapshot.range.end <= Time.current ? (@snapshot.range.end + 1.day).strftime("%Y-%m") : nil
  end
end
