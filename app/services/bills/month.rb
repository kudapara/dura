module Bills
  # Read model for the Bills page: this household month's totals (committed,
  # paid, still due) and the open occurrences grouped Overdue / Due soon /
  # Later, in the household's time zone and month_start_day.
  #
  # It materialises occurrences for its window first (Bills::Occurrences), so
  # every figure below is a real row. Nothing here moves money.
  #
  # Per person (member_id:, the member filter): the lists keep the due dates
  # that member is responsible for or paid something towards, and
  # figures_for gives that member's committed, paid and still due. This is
  # the one place per-person bill figures are built:
  #
  #   committed  their share of each due date (Bill#shares_for, Bills::Split)
  #   paid       live payments whose spend they recorded (entry.created_by),
  #              whoever's bill it was: a payment by A on B's bill is "paid by
  #              A", counts for A, and pays the bill for everyone. No IOU is
  #              made here (envelope IOUs already exist).
  #   still due  what is left on each due date, owed by the responsible
  #              members who haven't paid their share (Month.person_split).
  #
  # Everyone's committed adds up to the household's, and so do still due and
  # paid (paid by someone no longer in the household is "others").
  class Month
    WINDOW_BACK = 1.year
    DUE_SOON_DAYS = 7

    # One due date, per person: share, paid (by payer) and still due.
    Breakdown = Struct.new(:shares, :paid, :owed, keyword_init: true)
    Figures = Struct.new(:committed_cents, :paid_cents, :still_due_cents, keyword_init: true)

    attr_reader :household, :range, :today, :member_id

    def initialize(household, at: Time.current, member_id: nil)
      @household = household
      @range = household.month_range(at)
      @today = at.in_time_zone(household.zone).to_date
      @member_id = member_id&.to_i
    end

    # Who owes and who paid on one due date. A skipped one owes nothing; what
    # is left is spread over the responsible members in proportion to the
    # part of their share they haven't paid themselves (Bills::Split), so the
    # parts add up to remaining_cents exactly.
    def self.person_split(occurrence, member_ids)
      shares = occurrence.bill.shares_for(occurrence.amount_cents, member_ids)
      paid = Hash.new(0)
      occurrence.payments.each do |payment|
        next if payment.entry.nil? || payment.entry.voided?
        paid[payment.entry.created_by_id] += payment.amount_cents
      end
      remaining = occurrence.skipped? ? 0 : occurrence.remaining_cents
      unpaid = shares.to_h { |id, cents| [ id, [ cents - paid[id], 0 ].max ] }
      owed = remaining.zero? ? shares.transform_values { 0 } : Bills::Split.apportion(remaining, unpaid)
      Breakdown.new(shares: shares, paid: paid, owed: owed)
    end

    # The household's members, oldest account first (the chips' order).
    def members
      @members ||= household.memberships.includes(:user).order(:user_id).map(&:user)
    end

    def member_ids = @member_ids ||= members.map(&:id)

    def prepare!
      Bills::Occurrences.ensure_for(household, from: window_start, to: window_end)
      self
    end

    def window_start = [ today - WINDOW_BACK, range.begin.to_date ].min
    def window_end = [ range.end.to_date, today + DUE_SOON_DAYS ].max

    # The household month's dates (the range's end is exclusive).
    def month_dates = @month_dates ||= range.begin.to_date..(range.end.to_date - 1)

    # Every due date in the window, whoever's it is.
    def all_occurrences
      @all_occurrences ||= household.bill_occurrences.includes({ bill: :shares }, payments: { entry: :created_by })
        .where(due_on: window_start..window_end).ordered.to_a
    end

    # The lists: everyone's, or the filtered member's.
    def occurrences
      @occurrences ||= member_id ? all_occurrences.select { |o| involves?(o, member_id) } : all_occurrences
    end

    def all_month_occurrences
      @all_month_occurrences ||= all_occurrences.select { |o| month_dates.cover?(o.due_on) }
    end

    def month_occurrences
      @month_occurrences ||= occurrences.select { |o| month_dates.cover?(o.due_on) }
    end

    def breakdown(occurrence)
      (@breakdowns ||= {})[occurrence.id] ||= self.class.person_split(occurrence, member_ids)
    end

    def responsible?(occurrence, user_id) = breakdown(occurrence).shares.key?(user_id)

    # Responsible for it, or paid something towards it.
    def involves?(occurrence, user_id)
      responsible?(occurrence, user_id) || breakdown(occurrence).paid[user_id].positive?
    end

    # Multi-currency: the plain *_cents figures are the home currency's (a
    # single-currency household's are exactly as before); *_by_currency hold
    # every currency, home first. Never one summed figure across currencies.
    def home = household.currency_code
    def in_home(list) = list.select { |o| o.bill.currency_code == home }
    def currency_codes = ([ home ] + all_month_occurrences.map { it.bill.currency_code }.uniq.sort).uniq
    def multi_currency? = currency_codes.size > 1

    # --- The three totals (this month, the whole household) ------------------

    def committed_cents = committed_in(in_home(all_month_occurrences))
    def committed_in(list) = list.reject(&:skipped?).sum(&:amount_cents)

    def paid_cents = paid_in(in_home(all_month_occurrences))
    def paid_in(list) = list.reject(&:skipped?).sum { |o| [ o.paid_cents, o.amount_cents ].min }

    def still_due_cents = committed_cents - paid_cents

    # { "USD" => { committed:, paid:, still_due: }, "ZWG" => ... }
    def totals_by_currency
      @totals_by_currency ||= currency_codes.index_with do |code|
        list = all_month_occurrences.select { |o| o.bill.currency_code == code }
        committed, paid = committed_in(list), paid_in(list)
        { committed: committed, paid: paid, still_due: committed - paid }
      end
    end

    # Unpaid occurrences from before this month: not in committed_cents, but
    # still owed, so the page says so on its own line. With a member, their
    # part of it.
    def carried_over_cents(user_id = member_id)
      before = in_home(all_occurrences.select { |o| o.open? && o.due_on < month_dates.begin })
      user_id ? before.sum { |o| breakdown(o).owed[user_id].to_i } : before.sum(&:remaining_cents)
    end

    # --- Per person (this month) ---------------------------------------------

    # Per person, home currency only (each bill's own figures never add across
    # currencies; the page lists other currencies separately).
    def figures_for(user_id)
      counted = in_home(all_month_occurrences).reject(&:skipped?)
      Figures.new(
        committed_cents: counted.sum { |o| breakdown(o).shares[user_id].to_i },
        paid_cents: counted.sum { |o| [ breakdown(o).paid[user_id], o.amount_cents ].min },
        still_due_cents: counted.sum { |o| breakdown(o).owed[user_id].to_i }
      )
    end

    # The totals the page shows: the filtered member's, or the household's.
    def totals
      return figures_for(member_id) if member_id
      Figures.new(committed_cents: committed_cents, paid_cents: paid_cents, still_due_cents: still_due_cents)
    end

    # The month bar: what each member has paid, in member order, then anyone
    # who has left (others_paid_cents) and what is still to go. The parts
    # add up to committed_cents.
    def paid_by_member
      @paid_by_member ||= member_ids.index_with { |id| figures_for(id).paid_cents }
    end

    def others_paid_cents = paid_cents - paid_by_member.values.sum

    # --- Grouping -------------------------------------------------------------

    def open_occurrences = occurrences.select(&:open?)
    def overdue = open_occurrences.select { |o| o.due_on < today }
    def due_soon = open_occurrences.select { |o| o.due_on >= today && o.due_on <= today + DUE_SOON_DAYS }
    def later = open_occurrences.select { |o| o.due_on > today + DUE_SOON_DAYS }
    def paid = month_occurrences.select(&:paid?)
    def skipped = month_occurrences.select(&:skipped?)

    # Who recorded the live payments on a due date, in order (the row's avatars).
    def payers(occurrence)
      occurrence.payments.filter_map { |p| p.entry.created_by if p.entry && !p.entry.voided? }.uniq
    end

    # What is still promised out of each envelope this month (everyone's).
    def promised_by_envelope
      @promised_by_envelope ||= all_month_occurrences.reject(&:skipped?).group_by { |o| o.bill.envelope_id }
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

    # With the member filter, only the due dates that member is in.
    def page_occurrences
      @page_occurrences ||= begin
        list = household.bill_occurrences.includes({ bill: :shares }, payments: { entry: :created_by })
          .where(due_on: window_start..next_month_dates.end).ordered.to_a
        member_id ? list.select { |o| involves?(o, member_id) } : list
      end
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
