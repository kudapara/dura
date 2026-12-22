class DigestsMailer < ApplicationMailer
  helper ConsentsHelper # Q-1: AI status next to the weekly check-in
  ENVELOPE_ROWS = 12

  # Monday summary for one member of one shared household. Re-checks every
  # recipient rule at send time (they may have unsubscribed since the job ran),
  # so a mail that shouldn't go out has no recipient and isn't delivered.
  def weekly(user, household, period_start)
    @user, @household, @period_start = user, household, period_start.to_date
    return unless deliverable?

    @snapshot = Ledger::Snapshot.new(household)
    @insight = household.insights.weekly.where(dismissed_at: nil).find_by(period_start: @period_start)
    @envelopes = @snapshot.spendable
    @needs = @envelopes.filter_map { |e| [ e, @snapshot.need_cents(e) ] if @snapshot.need_cents(e).positive? }
    @last_week = last_week_spends
    @url = root_url
    @unsubscribe_url = digest_unsubscribe_url(token: user.generate_token_for(:digest_unsubscribe))

    headers["List-Unsubscribe"] = "<#{@unsubscribe_url}>"
    headers["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click"
    mail to: user.email_address, subject: "Your week at #{household.name}"
  end

  private
    def deliverable?
      !@user.disabled? && @user.digest_subscribed? && @user.reachable_by_email? &&
        Households::WeeklyDigestJob.sends_for?(@household) && @household.memberships.exists?(user: @user)
    end

    # The previous Monday to Sunday in the household's time zone, home
    # currency only (a spend is in its budget envelope's currency).
    def last_week_spends
      zone = @household.zone
      from = zone.local(@period_start.year, @period_start.month, @period_start.day) - 7.days
      range = from...(from + 7.days)
      scope = @household.spends.joins(:entry, :budget_envelope)
        .where(entries: { voided_at: nil, occurred_at: range }, envelopes: { currency_code: @household.currency_code })
      { total_cents: scope.sum("spends.amount_cents").to_i, count: scope.count, from: range.begin.to_date, to: (range.end - 1.day).to_date }
    end
end
