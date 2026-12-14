module Bills
  # Read model for the Bills page: this household month's totals (committed,
  # paid, still due) and the open occurrences grouped Overdue / Due soon /
  # Later, in the household's time zone and month_start_day.
  #
  # It materialises occurrences for its window first (Bills::Occurrences), so
  # every figure below is a real row. Nothing here moves money.
  class Month
    WINDOW_BACK = 1.year
    DUE_SOON_DAYS = 7

    attr_reader :household, :range, :today

    def initialize(household, at: Time.current)
      @household = household
      @range = household.month_range(at)
      @today = at.in_time_zone(household.zone).to_date
    end

    def prepare!
      Bills::Occurrences.ensure_for(household, from: window_start, to: window_end)
      self
    end

    def window_start = [ today - WINDOW_BACK, range.begin.to_date ].min
    def window_end = [ range.end.to_date, today + DUE_SOON_DAYS ].max

    # The household month's dates (the range's end is exclusive).
    def month_dates = @month_dates ||= range.begin.to_date..(range.end.to_date - 1)

    def occurrences
      @occurrences ||= household.bill_occurrences.includes(:bill, payments: :entry)
        .where(due_on: window_start..window_end).ordered.to_a
    end

    def month_occurrences
      @month_occurrences ||= occurrences.select { |o| month_dates.cover?(o.due_on) }
    end

    # --- The three totals (this month) ---------------------------------------

    def committed_cents = month_occurrences.reject(&:skipped?).sum(&:amount_cents)

    def paid_cents = month_occurrences.reject(&:skipped?).sum { |o| [ o.paid_cents, o.amount_cents ].min }

    def still_due_cents = committed_cents - paid_cents

    # Unpaid occurrences from before this month: not in committed_cents, but
    # still owed, so the page says so on its own line.
    def carried_over_cents
      open_occurrences.select { |o| o.due_on < month_dates.begin }.sum(&:remaining_cents)
    end

    # --- Grouping -------------------------------------------------------------

    def open_occurrences = occurrences.select(&:open?)
    def overdue = open_occurrences.select { |o| o.due_on < today }
    def due_soon = open_occurrences.select { |o| o.due_on >= today && o.due_on <= today + DUE_SOON_DAYS }
    def later = open_occurrences.select { |o| o.due_on > today + DUE_SOON_DAYS }
    def paid = month_occurrences.select(&:paid?)
    def skipped = month_occurrences.select(&:skipped?)

    # What is still promised out of each envelope this month.
    def promised_by_envelope
      @promised_by_envelope ||= month_occurrences.reject(&:skipped?).group_by { |o| o.bill.envelope_id }
        .transform_values { |os| os.sum(&:remaining_cents) }
    end

    def promised_cents(envelope) = promised_by_envelope[envelope.id].to_i

    # --- The Bills page: nothing vanishes -------------------------------------
    # The page looks one household month further ahead, so a bill first due
    # next month shows the moment it is added (audit IA-5). The totals above
    # stay this month's.

    THIS_WEEK_DAYS = 6

    def next_month_dates
      @next_month_dates ||= begin
        nxt = household.month_range(range.end + 1.hour)
        nxt.begin.to_date..(nxt.end.to_date - 1)
      end
    end

    def prepare_page!
      prepare!
      Bills::Occurrences.ensure_for(household, from: window_start, to: next_month_dates.end)
      self
    end

    def page_occurrences
      @page_occurrences ||= household.bill_occurrences.includes(:bill, payments: :entry)
        .where(due_on: window_start..next_month_dates.end).ordered.to_a
    end

    # Ordered groups for the page: [key, title, occurrences]. Empty ones are kept
    # so the caller decides what to show.
    def page_groups
      open = page_occurrences.select(&:open?)
      week_end = today + THIS_WEEK_DAYS
      [
        [ :overdue, "Overdue", open.select { |o| o.due_on < today } ],
        [ :this_week, "Due this week", open.select { |o| o.due_on.between?(today, week_end) } ],
        [ :later, "Later this month", open.select { |o| o.due_on > week_end && month_dates.cover?(o.due_on) } ],
        [ :next_month, "Next month", open.select { |o| o.due_on > week_end && next_month_dates.cover?(o.due_on) } ],
        [ :paid, "Paid", page_occurrences.select { |o| o.paid? && month_dates.cover?(o.due_on) } ],
        [ :skipped, "Skipped", page_occurrences.select { |o| o.skipped? && month_dates.cover?(o.due_on) } ]
      ]
    end

    # Everything open, in due order, for the counts in headings.
    def open_count = open_occurrences.size
  end
end
