require "test_helper"

# Who put in what toward a goal, from the ledger: moves and cash-ins per
# member (net of what they took out), spends and settles on their own line,
# undone entries never, and nothing from before the goal was set.
class Goals::ContributionsTest < ActiveSupport::TestCase
  setup do
    @kuda = create_user("Kuda")
    @household = create_household(user: @kuda, name: "Moyo family", goal_cents: 100_000)
    @rudo = create_user("Rudo")
    @household.memberships.create!(user: @rudo, role: "member")
    @piggy = @household.piggy
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
    cash_in!(@household, { @groceries => 200_000, @transport => 50_000 })
  end

  def move!(cents, user: @kuda, from: @groceries, to: @piggy, **opts)
    Ledger::MoveCash.call(household: @household, user: user, from_id: from.id, to_id: to.id, amount_cents: cents, **opts)
  end

  def contributions(envelope = @piggy, today: nil) = Goals::Contributions.new(envelope.reload, today: today)
  def cents_for(c, user) = c.members.find { |m| m.user_id == user.id }.cents

  test "each member's moves count for them, net of what they took out" do
    move!(30_000)
    move!(20_000, user: @rudo)
    move!(5_000, user: @rudo, from: @piggy, to: @groceries)
    c = contributions
    assert_equal 30_000, cents_for(c, @kuda)
    assert_equal 15_000, cents_for(c, @rudo)
    assert c.breakdown?
    assert_equal [ "Kuda", "Rudo" ], c.members.map(&:name)
    assert_equal @piggy.balance_cents, c.already_there_cents + c.members.sum(&:cents) + c.spent_cents + c.other_cents
  end

  test "cash put straight into the goal envelope counts for whoever recorded it" do
    cash_in!(@household, { @piggy => 12_000 }, user: @rudo)
    assert_equal 12_000, cents_for(contributions, @rudo)
  end

  test "undone entries never count" do
    entry = move!(40_000, user: @rudo)
    move!(10_000)
    Ledger::Reverse.call(household: @household, user: @kuda, entry_id: entry.id)
    c = contributions
    assert_equal 0, cents_for(c, @rudo)
    assert_equal 10_000, cents_for(c, @kuda)
    assert_equal 10_000, c.progress.saved_cents
  end

  test "attribution: one partner records the other's contribution" do
    entry = move!(25_000, attributed_to_id: @rudo.id)
    assert_equal @rudo.id, entry.attributed_to_id
    assert_equal @kuda.id, entry.created_by_id
    c = contributions
    assert_equal 25_000, cents_for(c, @rudo)
    assert_equal 0, cents_for(c, @kuda)
  end

  test "attributing to yourself stores nothing; to an outsider is refused" do
    assert_nil move!(1_000, attributed_to_id: @kuda.id).attributed_to_id
    outsider = create_user("Tendai")
    create_household(user: outsider)
    error = assert_raises(Ledger::Error) { move!(1_000, attributed_to_id: outsider.id) }
    assert_match "household", error.message
    assert_equal 1_000, @piggy.reload.balance_cents
  end

  test "attribution never changes the ledger" do
    move!(25_000, attributed_to_id: @rudo.id)
    assert_ledger_consistent(@household)
    assert_equal 25_000, @piggy.reload.balance_cents
    assert_equal 175_000, @groceries.reload.balance_cents
  end

  test "spends and settles from the goal envelope are shown on their own line" do
    move!(50_000, to: @transport)
    Goals::Set.call(@transport, name: "Car service", target_cents: 80_000)
    spend!(@household, @transport, 7_000)
    spend!(@household, @groceries, 3_000, cash: @transport)
    Ledger::Settle.call(household: @household, user: @rudo, debtor_id: @groceries.id, creditor_id: @transport.id, amount_cents: 1_000)
    c = contributions(@transport)
    assert_equal(-9_000, c.spent_cents)
    # Set today, so today's cash-in and move both count (the whole day does).
    assert_equal 100_000, cents_for(c, @kuda)
    assert_equal 0, cents_for(c, @rudo)
    assert_equal 0, c.already_there_cents
    assert_equal @transport.balance_cents, c.already_there_cents + c.members.sum(&:cents) + c.spent_cents + c.other_cents
  end

  test "a goal reset starts the count again; what was there is 'already there'" do
    travel_to 10.days.ago do
      move!(30_000)
    end
    Goals::Set.call(@piggy, name: "Holiday", target_cents: 150_000)
    move!(5_000, user: @rudo)
    c = contributions
    assert_equal @household.today, c.counted_since
    assert_equal 30_000, c.already_there_cents
    assert_equal 0, cents_for(c, @kuda)
    assert_equal 5_000, cents_for(c, @rudo)
  end

  test "segments split the bar by share of what was put in" do
    move!(30_000)
    move!(10_000, user: @rudo)
    segments = contributions.segments
    assert_equal [ 30.0, 10.0 ], segments.map(&:last)
    assert_equal [ @kuda.id, @rudo.id ], segments.map { |m, _| m.user_id }
    assert_not_equal segments.first.first.color, segments.last.first.color
  end

  test "a member who took out more than they put in gets no segment" do
    move!(30_000)
    move!(10_000, user: @rudo, from: @piggy, to: @groceries)
    segments = contributions.segments
    assert_equal 1, segments.size
    assert_equal 20.0, segments.first.last
  end

  test "projected finish month at the current pace" do
    @piggy.update_columns(goal_set_on: Date.new(2026, 6, 1))
    move!(20_000)
    c = contributions(today: Date.new(2026, 6, 11))
    # 20,000 in 10 days; 80,000 left is 40 more days.
    assert_equal Date.new(2026, 7, 21), c.projected_on
    assert_equal Date.new(2026, 7, 1), c.projected_month
    assert_nil contributions(today: Date.new(2026, 6, 3)).projected_on, "too early to tell"
  end

  test "a single-member household gets no breakdown" do
    solo = create_household(user: create_user("Chipo"))
    assert_not Goals::Contributions.new(solo.piggy).breakdown?
  end

  test "a member who left still shows, in the former colour" do
    move!(10_000, user: @rudo)
    @household.memberships.find_by(user: @rudo).destroy!
    c = contributions
    former = c.members.find { |m| m.user_id == @rudo.id }
    assert former.former?
    assert_equal Goals::Contributions::FORMER_COLOR, former.color
    assert c.breakdown?
  end

  test "another household's ledger never leaks in" do
    other = create_household(user: create_user("Farai"))
    cash_in!(other, { other.piggy => 9_999 })
    move!(1_000)
    c = contributions
    assert_equal 1_000, c.members.sum(&:cents)
    assert_equal 0, c.already_there_cents
  end
end
