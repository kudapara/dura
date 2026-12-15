require "test_helper"

# Debts::Plan is plain arithmetic, so these tests build items by hand and
# check the figures against sums worked out on paper.
class Debts::PlanTest < ActiveSupport::TestCase
  START = Date.new(2027, 1, 1)

  def item(key, balance, rate: 0, min: 0, schedule: nil)
    Debts::Plan::Item.new(key: key, name: key.capitalize, balance_cents: balance, annual_rate_bps: rate,
      minimum_cents: min, schedule: schedule, source: schedule ? :dura_loan : :external)
  end

  def plan(items, strategy: "highest_interest", extra: 0, **opts)
    Debts::Plan.new(items, strategy: strategy, extra_cents: extra, start_on: START, **opts)
  end

  test "monthly interest is APR / 12 on the balance, rounded half up to the cent" do
    assert_equal 1_000, Debts::Plan.monthly_interest(100_000, 1_200) # $1,000.00 at 12%: $10.00
    assert_equal 1, Debts::Plan.monthly_interest(150, 1_000)         # 1.25 cents -> 1
    assert_equal 1, Debts::Plan.monthly_interest(6, 10_000)          # 0.5 cents -> 1 (half up)
    assert_equal 0, Debts::Plan.monthly_interest(5, 10_000)          # 0.4166 -> 0
    assert_equal 0, Debts::Plan.monthly_interest(100_000, 0)
    assert_equal 0, Debts::Plan.monthly_interest(0, 2_400)
  end

  # Worked on paper, month by month (interest, then the $100.00 payment):
  #   1: 1000.00 + 10.00 = 1010.00 -> 910.00      7: 446.32 + 4.46 -> 350.78
  #   2:  910.00 +  9.10 =  919.10 -> 819.10      8: 350.78 + 3.51 -> 254.29
  #   3:  819.10 +  8.19 =  827.29 -> 727.29      9: 254.29 + 2.54 -> 156.83
  #   4:  727.29 +  7.27 =  734.56 -> 634.56     10: 156.83 + 1.57 ->  58.40
  #   5:  634.56 +  6.35 =  640.91 -> 540.91     11:  58.40 + 0.58 =   58.98, paid
  #   6:  540.91 +  5.41 =  546.32 -> 446.32
  # Interest: 10 + 9.10 + 8.19 + 7.27 + 6.35 + 5.41 + 4.46 + 3.51 + 2.54 + 1.57 + 0.58 = $58.98
  test "one card at 12% a year paying $100.00 a month: 11 months and $58.98 interest" do
    result = plan([ item("card", 100_000, rate: 1_200, min: 10_000) ])
    assert_equal 11, result.months
    assert_equal 5_898, result.interest_cents
    assert_equal Date.new(2027, 11, 1), result.debt_free_on
    assert_equal [ 91_000, 81_910, 72_729, 63_456, 54_091, 44_632, 35_078, 25_429, 15_683, 5_840, 0 ],
      result.timeline.map { it["card"] }
    row = result.rows.first
    assert_equal 1, row.position
    assert_equal 11, row.payoff_month
    assert_equal Date.new(2027, 11, 1), row.payoff_on
    assert_equal 5_898, row.interest_cents
    assert_equal 0, result.months_sooner, "one debt and no extra: the same as minimums only"
    assert_equal 0, result.interest_saved_cents
  end

  # $300.00 and $100.00 at 0%, $50.00 minimums each, so $100.00 a month goes to debt.
  # Smallest first: month 1 both pay $50.00 (250, 50); month 2 the $100.00 debt is
  # paid (200, 0); months 3 and 4 the whole $100.00 goes to the bigger one
  # (100, then 0). Minimums only: the $300.00 takes 6 months on its own.
  test "smallest balance first rolls a paid-off payment into the next debt" do
    result = plan([ item("big", 30_000, min: 5_000), item("small", 10_000, min: 5_000) ], strategy: "smallest_balance")
    assert_equal %w[small big], result.rows.map { it.item.key }
    assert_equal [ 2, 4 ], result.rows.map(&:payoff_month)
    assert_equal [ { "big" => 25_000, "small" => 5_000 }, { "big" => 20_000, "small" => 0 },
                   { "big" => 10_000, "small" => 0 }, { "big" => 0, "small" => 0 } ], result.timeline
    assert_equal 4, result.months
    assert_equal 6, result.baseline_months
    assert_equal 2, result.months_sooner
    assert_equal 0, result.interest_saved_cents, "nothing to save at 0%"
    assert_equal 10_000, result.monthly_budget_cents
  end

  # Card $500.00 at 24% ($25.00 minimum) and store $200.00 at 0% ($20.00 minimum), $55.00
  # extra: $100.00 a month. Highest interest first, month 1: the card gets
  # $10.00 interest (510.00), both minimums (485.00, 180.00), then the $55.00
  # rest goes to the card (430.00).
  test "highest interest first sends the extra to the dearest debt" do
    items = [ item("store", 20_000, min: 2_000), item("card", 50_000, rate: 2_400, min: 2_500) ]
    avalanche = plan(items, extra: 5_500)
    assert_equal %w[card store], avalanche.rows.map { it.item.key }
    assert_equal({ "store" => 18_000, "card" => 43_000 }, avalanche.timeline.first)

    snowball = plan(items, strategy: "smallest_balance", extra: 5_500)
    assert_equal %w[store card], snowball.rows.map { it.item.key }
    assert_operator avalanche.interest_cents, :<, snowball.interest_cents, "the dearest first costs less interest"
    assert_operator avalanche.interest_cents, :<, avalanche.baseline_interest_cents
    assert_operator avalanche.months_sooner, :>, 0
    assert_equal avalanche.baseline_interest_cents - avalanche.interest_cents, avalanche.interest_saved_cents
  end

  test "more extra brings the date forward" do
    items = [ item("card", 200_000, rate: 2_000, min: 6_000), item("store", 40_000, rate: 1_500, min: 2_000) ]
    dates = [ 0, 5_000, 20_000 ].map { plan(items, extra: it).debt_free_on }
    assert_equal dates.sort.reverse, dates
    assert_operator dates.first, :>, dates.last
  end

  test "a minimum that doesn't cover the interest never pays off and is left out of the date" do
    # $1,000.00 at 36%: $30.00 interest a month. $30.00 a month never brings it down.
    stuck = item("loan shark", 100_000, rate: 3_600, min: 3_000)
    fine = item("store", 10_000, min: 5_000)
    result = plan([ stuck, fine ], extra: 1_000)
    assert_equal [ "store", "loan shark" ], result.rows.map { it.item.key }
    row = result.stuck_rows.sole
    assert row.stuck?
    assert_nil row.payoff_month
    assert_nil row.position
    assert_equal 3_000, row.first_interest_cents
    assert_equal 2, result.months, "the date counts the store account only ($60.00 a month on $100.00)"
    assert_equal 6_000, result.monthly_budget_cents, "the stuck minimum isn't in the budget"

    assert_not plan([ item("loan shark", 100_000, rate: 3_600, min: 3_001) ]).rows.first.stuck?
  end

  test "a debt with no minimum is stuck, even at 0%" do
    result = plan([ item("aunt", 50_000) ])
    assert result.rows.first.stuck?
    assert_not result.payable?
    assert_equal 0, result.months
    assert_nil result.debt_free_on
  end

  test "nothing simulates past the cap" do
    # $1,000.00 at 12% paying $10.01: about 694 months, beyond the 600-month cap.
    result = plan([ item("card", 100_000, rate: 1_200, min: 1_001) ])
    assert result.capped?
    assert_nil result.months
    assert_nil result.debt_free_on
    assert_nil result.rows.first.payoff_month
    assert_equal 600, result.timeline.size
    assert_nil result.months_sooner
    assert_nil result.interest_saved_cents

    short = plan([ item("card", 100_000, rate: 1_200, min: 10_000) ], max_months: 5)
    assert short.capped?
    assert_equal 5, short.timeline.size
  end

  test "zero debts" do
    result = plan([], extra: 10_000)
    assert result.empty?
    assert_equal 0, result.months
    assert_nil result.debt_free_on
    assert_equal 0, result.interest_cents
    assert_empty result.rows
    assert_equal 0, result.months_sooner
  end

  test "paid-off debts (balance zero) are not in the plan" do
    result = plan([ item("done", 0, min: 5_000), item("store", 10_000, min: 5_000) ])
    assert_equal [ "store" ], result.rows.map { it.item.key }
  end

  # A Dura loan: $500.00 left as 5 instalments of $100.00, flat interest already in
  # the total. With $100.00 extra it is paid in 3 months (100+100, 100+100,
  # 100) instead of 5, and the interest saved is honestly zero.
  test "a Dura loan's extra payments bring the date forward but save no interest" do
    loan = item("piggy", 50_000, min: 10_000, schedule: [ 10_000 ] * 5)
    result = plan([ loan ], extra: 10_000)
    assert_equal 3, result.months
    assert_equal 5, result.baseline_months
    assert_equal 2, result.months_sooner
    assert_equal 0, result.interest_cents
    assert_equal 0, result.interest_saved_cents
    assert_equal [ 30_000, 10_000, 0 ], result.timeline.map { it["piggy"] }
  end

  test "a Dura loan's uneven last instalment is paid as agreed" do
    # $2,200.00 over 12 months: 11 x $183.33 + $183.37 (Loans::Schedule).
    loan = item("phone", 220_000, min: 18_333, schedule: Loans::Schedule.amounts(220_000, 12))
    result = plan([ loan ])
    assert_equal 12, result.months
    assert_equal 0, result.timeline.last["phone"]
    assert_equal 18_337, result.timeline[-2]["phone"]
  end

  test "highest interest first puts a Dura loan after an interest-bearing debt, however small" do
    loan = item("piggy", 5_000, min: 1_000, schedule: [ 1_000 ] * 5)
    card = item("card", 90_000, rate: 1_800, min: 3_000)
    assert_equal %w[card piggy], plan([ loan, card ]).rows.map { it.item.key }
    assert_equal %w[piggy card], plan([ loan, card ], strategy: "smallest_balance").rows.map { it.item.key }
  end

  test "ties keep the order the debts were given" do
    a = item("a", 10_000, rate: 1_000, min: 1_000)
    b = item("b", 10_000, rate: 1_000, min: 1_000)
    assert_equal %w[a b], plan([ a, b ]).rows.map { it.item.key }
    assert_equal %w[b a], plan([ b, a ], strategy: "smallest_balance").rows.map { it.item.key }
  end

  test "the same figures always give the same plan" do
    items = [ item("card", 123_457, rate: 2_199, min: 4_321), item("store", 54_321, rate: 999, min: 1_234) ]
    first = plan(items, extra: 777)
    second = plan(items, extra: 777)
    assert_equal first.timeline, second.timeline
    assert_equal first.interest_cents, second.interest_cents
    assert first.timeline.flat_map(&:values).all?(Integer), "cents stay whole numbers"
  end

  test "refuses an unknown strategy or a negative or fractional extra" do
    assert_raises(ArgumentError) { plan([], strategy: "biggest_first") }
    assert_raises(ArgumentError) { plan([], extra: -1) }
    assert_raises(ArgumentError) { plan([], extra: 10.5) }
  end
end
