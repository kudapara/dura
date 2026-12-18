module Investments
  # The sums for one investment, from the payments that have not been undone.
  # Plain arithmetic; nothing here is stored.
  #
  #   paid_cents       toward the investment: paid before Dura + payments
  #   charges_cents    extra costs on top: fees, taxes, interest
  #   paid_out_cents   everything that has left the household for it so far
  #   full_cost_cents  what it will have cost in all: the price (or what has
  #                    been paid, if more) plus the costs so far. Without a
  #                    price it is the same as paid_out_cents.
  class Summary
    TypeTotal = Struct.new(:charge_type, :amount_cents)
    MemberTotal = Struct.new(:user, :amount_cents)

    attr_reader :investment, :today

    def initialize(investment, today: nil)
      @investment = investment
      @today = today || investment.household.today
    end

    def payments
      @payments ||= investment.payments.live.newest_first
        .includes(:envelope, charges: :charge_type, entry: %i[created_by attributed_to]).to_a
    end

    def payments_cents = payments.sum(&:principal_cents)
    def paid_cents = investment.paid_before_cents + payments_cents
    def charges_cents = payments.sum(&:charges_cents)
    def paid_out_cents = paid_cents + charges_cents

    def priced? = investment.priced?
    def price_cents = investment.price_cents
    def remaining_cents = priced? ? [ price_cents - paid_cents, 0 ].max : 0
    def paid_up? = priced? && paid_cents >= price_cents
    def full_cost_cents = [ price_cents, paid_cents ].max + charges_cents

    # Whole percent for the bar, capped at 100.
    def percent = priced? ? [ paid_cents * 100 / price_cents, 100 ].min : 0

    # Extra costs for each cost type, biggest first.
    def charges_by_type
      @charges_by_type ||= payments.flat_map(&:charges).group_by(&:charge_type)
        .map { |type, lines| TypeTotal.new(type, lines.sum(&:amount_cents)) }
        .sort_by { [ -it.amount_cents, it.charge_type.name ] }
    end

    # { "fee" => cents, "tax" => cents, ... } for the kinds that have any.
    def charges_by_category
      charges_by_type.group_by { it.charge_type.category }.transform_values { |ts| ts.sum(&:amount_cents) }
    end

    # What each member has paid out (toward it and costs), biggest first. The
    # member is whose money it was: attributed_to, else whoever recorded it.
    def by_member
      @by_member ||= payments.group_by { it.entry.attributed_to || it.entry.created_by }
        .map { |user, ps| MemberTotal.new(user, ps.sum(&:total_cents)) }
        .sort_by { [ -it.amount_cents, it.user.id ] }
    end

    # Toward the investment in the household's current month.
    def this_month_cents
      range = investment.household.month_range(today.in_time_zone(investment.household.zone).noon)
      payments.select { range.cover?(it.entry.occurred_at) }.sum(&:principal_cents)
    end

    def planned? = investment.monthly_payment_cents.positive?
    def due_on = investment.target_on

    # Whole calendar months to the finish-by date (a part month counts as
    # one); 0 once it has passed, nil without a date.
    def months_left
      return nil unless due_on
      return 0 if due_on < today
      months = (due_on.year * 12 + due_on.month) - (today.year * 12 + today.month)
      months += 1 if due_on.day > today.day
      [ months, 1 ].max
    end

    # What a month needs to finish by the date. nil without one or when done.
    def monthly_needed_cents
      return nil unless due_on && remaining_cents.positive?
      months = months_left
      months.zero? ? remaining_cents : (remaining_cents.to_f / months).ceil
    end

    # How many more planned payments the price needs, and the month the last
    # one lands in. nil without a price, a plan or anything left.
    def payments_to_go
      return nil unless planned? && remaining_cents.positive?
      (remaining_cents.to_f / investment.monthly_payment_cents).ceil
    end

    def projected_on = (n = payments_to_go) && today.beginning_of_month >> n

    # Does the planned monthly payment get there by the date?
    def on_track? = (needed = monthly_needed_cents) && planned? && investment.monthly_payment_cents >= needed
  end
end
