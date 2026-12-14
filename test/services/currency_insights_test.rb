require "test_helper"

# Multi-currency slice 5: the coach, the weekly digest, the recap and the
# stamps never add amounts across currencies. Home-currency figures stay home
# only; rows in another currency say so.
class CurrencyInsightsTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    travel_to Time.utc(2026, 10, 19, 5, 30) # Monday 07:30 in Harare
    @household = create_household(name: "Moyo family")
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    @zig = @household.envelopes.create!(name: "ZiG food", currency_code: "ZWG", monthly_budget_cents: 500_000)
    cash_in!(@household, { @groceries => 20_000 }, electronic: 21_000)
    cash_in!(@household, { @zig => 300_000 }, electronic: 330_000)
    last_week = Time.utc(2026, 10, 14, 10)
    spend!(@household, @groceries, 4_000, occurred_at: last_week)
    spend!(@household, @zig, 90_000, occurred_at: last_week)
  end

  teardown { travel_back }

  test "the recap counts home-currency money only" do
    recap = Recaps::Summary.new(@household, at: Time.utc(2026, 10, 14, 10))
    assert_equal 4_000, recap.spent_cents
    assert_equal 21_000, recap.cash_in_cents
    assert_equal 1_000, recap.exchange_cents
    assert_equal [ @groceries ], recap.top_envelopes.map(&:envelope)
    assert_equal 100, recap.top_envelopes.sole.share_pct
    refute_includes recap.card(amounts: true).values.join(" "), "ZiG"
  end

  test "the exchange-hawk stamp sees home-currency cash-ins only" do
    assert_equal [ [ 21_000, 1_000 ] ], Gamification::Stamps.monthly_exchange(@household).map { |row| row.map(&:to_i) }
  end

  test "the weekly digest keeps the totals home and shows each envelope in its own currency" do
    mail = DigestsMailer.weekly(@user, @household, Date.new(2026, 10, 19))
    text = mail.text_part.decoded
    assert_includes text, "Cash in envelopes: $160.00, also ZiG2,100.00"
    assert_includes text, "Last week (12 Oct to 18 Oct): $40.00 spent in 1 spend."
    assert_includes text, "- ZiG food: ZiG2,100.00 left, ZiG900.00 of ZiG5,000.00 spent"
    assert_includes CGI.unescapeHTML(mail.html_part.decoded), "Also ZiG2,100.00"
  end

  test "the coach context tags rows with their currency once there is a second one" do
    context = Coach::Context.new(@household).to_h
    assert_equal "USD", context[:currency][:totals_are_in]
    assert_equal [ "ZWG" ], context[:currency][:others].pluck(:code)
    zig = context[:envelopes].find { it[:name] == "ZiG food" }
    assert_equal [ "ZWG", 2_100.0, 900.0 ], zig.values_at(:currency, :balance, :spent_this_month)
    assert_equal "USD", context[:envelopes].find { it[:name] == "Groceries" }[:currency]
    zig_spend = context[:recent_entries].find { it[:kind] == "spend" && it[:envelope] == "ZiG food" }
    assert_equal "ZWG", zig_spend[:currency]
    assert_equal 10.0, context[:exchange_cost][:this_month] # the $10 on the USD cash-in; never the ZiG300
  end

  test "an exchange shows in the coach's recent entries with both currencies" do
    Ledger::Exchange.call(household: @household, user: @user, from_id: @groceries.id, to_id: @zig.id, from_cents: 1_000, to_cents: 30_000)
    row = Coach::Context.new(@household).to_h[:recent_entries].find { it[:kind] == "exchange" }
    assert_equal [ "Groceries", "ZiG food", 10.0, "USD", 300.0, "ZWG" ],
      row.values_at(:from, :to, :gave, :gave_currency, :got, :got_currency)
  end

  test "coach tools say which currency each row is in, and that totals are home only" do
    tools = Coach::Tools.for(@household).index_by(&:name)
    spending = tools["spending_by_envelope"].execute[:envelopes].index_by { it[:name] }
    assert_equal [ "ZWG", 900.0 ], spending["ZiG food"].values_at(:currency, :spent)
    assert_equal "USD", spending["Groceries"][:currency]
    assert_equal "ZWG", tools["affordability"].execute(amount: 100, envelope: "ZiG food")[:currency]
    recap = tools["month_recap"].execute(month: "2026-10")
    assert_equal [ "USD", 40.0 ], recap.values_at(:totals_currency, :spent)
  end

  test "a single-currency household's coach data has no currency fields" do
    household = create_household(name: "One currency")
    groceries = env(household, "Groceries")
    cash_in!(household, { groceries => 5_000 })
    context = Coach::Context.new(household).to_h
    assert_equal({ code: "USD", symbol: "$" }, context[:currency])
    assert context[:envelopes].none? { it.key?(:currency) }
    assert context[:recent_entries].none? { it.key?(:currency) || it.key?(:cash_currency) }
    tools = Coach::Tools.for(household).index_by(&:name)
    assert tools["spending_by_envelope"].execute[:envelopes].none? { it.key?(:currency) }
    refute tools["month_recap"].execute.key?(:totals_currency)
  end
end
