# A plan that repeats from an anchor date: a bill's due date, or expected
# income's pay date. One place decides what "monthly" means, so a monthly
# plan anchored on the 31st is the 28th in February and the 31st again in
# March, never drifting.
#
# The including model provides `repeat` (one of REPEATS) and `repeat_anchor`
# (the first date).
module RepeatSchedule
  extend ActiveSupport::Concern

  REPEATS = %w[none weekly monthly yearly].freeze

  def repeating? = repeat != "none"

  # The nth date, counting the anchor as 0.
  def occurrence_date(n)
    case repeat
    when "weekly" then repeat_anchor + 7 * n
    when "monthly" then anchored_month(n)
    when "yearly" then anchored_month(12 * n)
    else
      raise ArgumentError, "a plan that doesn't repeat has one date" if n.positive?
      repeat_anchor
    end
  end

  # Dates in from..to, inclusive. Cheap enough to walk: a weekly plan is 52
  # steps a year, and callers only walk active plans.
  def due_dates_between(from, to)
    return [] if repeat_anchor > to || from > to
    dates = []
    n = 0
    loop do
      date = occurrence_date(n)
      break if date > to
      dates << date if date >= from
      n += 1
      break if repeat == "none"
    end
    dates
  end

  private
    # Keeps the anchor day, so month ends never drift (31 Jan -> 28 Feb -> 31 Mar).
    def anchored_month(months)
      month = repeat_anchor.month - 1 + months
      year = repeat_anchor.year + month / 12
      month = month % 12 + 1
      day = [ repeat_anchor.day, Date.new(year, month, -1).day ].min
      Date.new(year, month, day)
    end
end
