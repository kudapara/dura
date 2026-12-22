module Notifications
  # The notifications the calendar causes, worked out once a day per
  # household and per savings group (Notifications::DatesSchedulerJob), in
  # that household's or group's own zone. Bill reminders are not here: they
  # keep their own schedule at each person's own time (BillReminders).
  #
  # Every kind's key carries the date or month it is about, so running a
  # slot twice tells nobody twice.
  module Dates
    LAPSED = { 7 => 7...14, 21 => 21...28 }.freeze

    module_function

    # 08:00 in the household's zone.
    def household_morning(household, today)
      loan_payments(household, today)
      return if household.pocket?

      recaps(household, today)
      nothing_recorded(household, today)
    end

    # 18:00 in the household's zone.
    def household_evening(household, today)
      income(household, today)
      Coach::HeadsUpJob.perform_later(household.id) if today.wday == Coach::HeadsUpJob::WDAY && !household.pocket?
    end

    # 08:00 in the group's zone.
    def group_morning(group, today)
      cycle = group.open_cycle or return
      index = cycle.month_indexes.find { |i| cycle.due_on(i) == today } or return

      Kinds::MukandoContributionDue.owing(cycle, index).each do |member|
        Notifications.publish(:mukando_contribution_due, subject: member, params: { cycle_id: cycle.id, month_index: index })
      end
      if (turn = cycle.turn_for(index + 1))
        Notifications.publish(:mukando_payout_next, subject: turn, params: { month_index: index + 1 })
      end
    end

    def loan_payments(household, today)
      household.loans.outstanding.includes(:instalments, :events).find_each do |loan|
        loan.schedule.rows.reject(&:settled?).each do |row|
          if row.due_on == today
            Notifications.publish(:loan_instalment_due, subject: loan, household: household, params: { due_on: row.due_on.iso8601 })
          elsif row.due_on == today - 1
            Notifications.publish(:loan_instalment_missed, subject: loan, household: household, params: { due_on: row.due_on.iso8601 })
          end
        end
      end
    end

    # Income expected today that no cash-in has been matched to yet.
    def income(household, today)
      ExpectedIncomes::Occurrences.ensure_for(household, from: today, to: today)
      household.expected_income_occurrences.where(expected_on: today).includes(:received_entry, :expected_income).each do |occurrence|
        next unless occurrence.open? && !occurrence.expected_income.archived?
        Notifications.publish(:income_expected, subject: occurrence, household: household)
      end
    end

    # The first morning of a new household month: last month's recap, and on
    # the first morning of a new year, the year's too.
    def recaps(household, today)
      start = household.month_range(household.zone.local(today.year, today.month, today.day, 12)).begin.to_date
      return unless start == today

      yesterday = household.zone.local(today.year, today.month, today.day) - 12.hours
      month = Recaps::Summary.new(household, kind: :month, at: yesterday)
      Notifications.publish(:recap_ready, subject: household, household: household, params: { period: month.short_label }) unless month.empty?
      return unless start.month == 1

      year = Recaps::Summary.new(household, kind: :year, at: yesterday)
      Notifications.publish(:recap_ready, subject: household, household: household, params: { period: year.short_label }) unless year.empty?
    end

    # Told once in the second week of silence and once in the fourth.
    def nothing_recorded(household, today)
      last = household.entries.order(:id).last or return
      days = (today - last.created_at.in_time_zone(household.zone).to_date).to_i
      mark = LAPSED.find { |_, window| window.cover?(days) }&.first or return
      Notifications.publish(:nothing_recorded, subject: household, household: household, params: { last_entry_id: last.id, days: mark })
    end
  end
end
