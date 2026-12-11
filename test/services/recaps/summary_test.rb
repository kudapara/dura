require "test_helper"

# The recap reads the same live entries as the table and the month summary, so
# these tests pin it to Ledger::Snapshot and to the twelve months of a year.
class Recaps::SummaryTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 12, 11, 12)
    @household = create_household(goal_cents: 100_000)
    @piggy = @household.piggy
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
    cash_in!(@household, { @groceries => 30_000, @transport => 10_000, @piggy => 5_000 }, electronic: 47_000)
    spend!(@household, @groceries, 7_500)
    spend!(@household, @transport, 2_500)
    @household.stamps.create!(key: "first_stuffing", awarded_at: Time.zone.local(2026, 12, 2, 9))
    @household.stamps.create!(key: "square_deal", awarded_at: Time.zone.local(2026, 1, 20, 9))
  end

  teardown { travel_back }

  test "a month's money figures are the month summary's, to the cent" do
    summary = Recaps::Summary.new(@household)
    snapshot = Ledger::Snapshot.new(@household)

    assert_equal snapshot.range, summary.range
    assert_equal snapshot.electronic_cents, summary.cash_in_cents
    assert_equal snapshot.exchange_cost_cents, summary.exchange_cents
    assert_equal snapshot.saved_cents, summary.saved_cents
    assert_equal snapshot.forgiven_cents, summary.forgiven_cents
    assert_equal snapshot.spendable.sum { |e| snapshot.spent_cents(e) }, summary.spent_cents
    [ @groceries, @transport ].each do |envelope|
      assert_equal snapshot.spent_cents(envelope), summary.top_envelopes.find { |top| top.envelope == envelope }.spent_cents
    end
  end

  test "a year is the sum of its twelve months" do
    year = Recaps::Summary.new(@household, kind: :year, at: Time.zone.local(2026, 12, 11, 12))
    months = (1..12).map do |month|
      Recaps::Summary.new(@household, at: @household.zone.local(2026, month, @household.month_start_day) + 1.hour)
    end

    assert_equal 2026, year.year
    assert_equal months.sum(&:spent_cents), year.spent_cents
    assert_equal months.sum(&:cash_in_cents), year.cash_in_cents
    assert_equal months.sum(&:saved_cents), year.saved_cents
    assert_equal months.sum(&:entries_count), year.entries_count
  end

  test "stamps are only the ones earned in the period" do
    month = Recaps::Summary.new(@household)
    year = Recaps::Summary.new(@household, kind: :year, at: Time.zone.local(2026, 12, 11, 12))

    assert_equal [ "first_stuffing" ], month.stamps.map(&:key)
    assert_equal %w[ square_deal first_stuffing ], year.stamps.map(&:key)
    assert_equal "First stuffing", month.stamps.first.name
  end

  test "the best streak counts consecutive days inside the period" do
    [ 5, 6, 7 ].each { |day| spend!(@household, @groceries, 100, occurred_at: Time.zone.local(2026, 12, day, 10)) }
    assert_equal 3, Recaps::Summary.new(@household).best_streak
  end

  test "the share card hides amounts and the household name by default" do
    summary = Recaps::Summary.new(@household)
    safe = summary.card

    assert_not safe.key?(:cash_in)
    assert_not safe.key?(:spent)
    assert_not safe.key?(:household)
    assert_equal summary.spent_share, safe[:spent_share]
    assert_equal summary.entries_count, safe[:entries]
    assert safe[:top].none? { |top| top.key?(:spent) }

    with_amounts = summary.card(amounts: true)
    assert_equal @household.format_money(summary.spent_cents), with_amounts[:spent]
    assert_equal @household.format_money(summary.cash_in_cents), with_amounts[:cash_in]
    assert with_amounts[:top].all? { |top| top.key?(:spent) }

    assert_equal "Test family", summary.card(name: true)[:household]
  end

  test "a pocket's recap reads only the pocket" do
    owner = owner_of(@household)
    pocket = Users::Pocket.find_or_create_for(owner, like: @household)
    cash_in!(pocket, { pocket.envelopes.find_by!(name: "Spending") => 1_000 })

    pocket_summary = Recaps::Summary.new(pocket)
    assert_equal 1_000, pocket_summary.cash_in_cents
    assert_equal 0, pocket_summary.spent_cents
    assert_equal 0, Recaps::Summary.new(@household).top_envelopes.count { |top| top.envelope.household_id == pocket.id }
  end
end
