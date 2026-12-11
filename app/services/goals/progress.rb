module Goals
  # Plain arithmetic for one envelope's savings goal. Progress is the
  # envelope's own balance (the cash in it): a contribution is an ordinary
  # move into the envelope, so undoing the move drops progress by itself.
  # Money lent out of the piggy is not cash and never counts (R14).
  class Progress
    attr_reader :envelope, :today

    def initialize(envelope, today: nil)
      @envelope = envelope
      @today = today || envelope.household.today
    end

    def goal? = envelope.goal_cents.positive?
    def target_cents = envelope.goal_cents
    def saved_cents = [ envelope.balance_cents, 0 ].max
    def remaining_cents = goal? ? [ target_cents - saved_cents, 0 ].max : 0
    def reached? = goal? && saved_cents >= target_cents
    def due_on = envelope.goal_due_on

    # Whole percent for the bar, capped at 100.
    def percent
      return 0 unless goal?
      [ saved_cents * 100 / target_cents, 100 ].min
    end

    # Whole calendar months left (a part month counts as one); 0 once the date
    # has passed.
    def months_left
      return nil unless due_on
      return 0 if due_on < today
      months = (due_on.year * 12 + due_on.month) - (today.year * 12 + today.month)
      months += 1 if due_on.day > today.day
      [ months, 1 ].max
    end

    # What to put in a month to land on the date. nil without a date or when done.
    def monthly_cents
      return nil unless due_on && remaining_cents.positive?
      months = months_left
      months.zero? ? remaining_cents : (remaining_cents.to_f / months).ceil
    end

    # Where a straight line from the day the goal was set to the target date
    # says the envelope should be by today.
    def expected_cents
      return nil unless goal? && due_on && envelope.goal_set_on
      total = (due_on - envelope.goal_set_on).to_i
      return target_cents if total <= 0
      elapsed = (today - envelope.goal_set_on).to_i.clamp(0, total)
      target_cents * elapsed / total
    end

    # How far off that line: positive is ahead, negative behind, nil when
    # there is no line to measure against.
    def gap_cents
      expected = expected_cents
      expected && saved_cents - expected
    end

    # :reached, :ahead, :behind, or nil when there is no line to judge against
    # (or the goal has only just been set, so you are exactly on it).
    def state
      return :reached if reached?
      gap = gap_cents or return nil
      return nil if gap.zero?
      gap.positive? ? :ahead : :behind
    end
  end
end
