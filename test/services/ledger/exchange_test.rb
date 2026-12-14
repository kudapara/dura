require "test_helper"

# Multi-currency slice 3: the exchange entry (R6-R10), its undo, the
# remembered rate (R8, AE4) and "change then pay" (F1, R11).
class Ledger::ExchangeTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    @transport = @household.envelopes.create!(name: "ZiG transport", currency_code: "ZWG")
    @rand = @household.envelopes.create!(name: "Rand", currency_code: "ZAR")
    cash_in!(@household, { @groceries => 10_000 })
  end

  def exchange!(from: @groceries, to: @transport, from_cents: 100, to_cents: 3_000, **opts)
    Ledger::Exchange.call(household: @household, user: @user, from_id: from.id, to_id: to.id,
      from_cents: from_cents, to_cents: to_cents, **opts)
  end

  test "AE1/AE3: $1 for ZiG 30 balances in each currency and moves both envelopes" do
    entry = exchange!
    assert_equal "exchange", entry.kind
    assert_equal 9_900, @groceries.reload.balance_cents
    assert_equal 3_000, @transport.reload.balance_cents

    by_currency = entry.postings.group_by(&:currency_code).transform_values { |ps| ps.sum(&:amount_cents) }
    assert_equal({ "USD" => 0, "ZWG" => 0 }, by_currency)
    assert_equal [ [ "Envelope", "USD", -100 ], [ "External", "USD", 100 ], [ "External", "ZWG", -3_000 ], [ "Envelope", "ZWG", 3_000 ] ],
      entry.postings.map { [ it.account_type, it.currency_code, it.amount_cents ] }

    x = entry.exchange
    assert_equal [ @groceries.id, @transport.id, 100, 3_000, "USD", "ZWG" ],
      [ x.from_envelope_id, x.to_envelope_id, x.from_cents, x.to_cents, x.from_currency_code, x.to_currency_code ]
    assert_equal Rational(30), x.rate.per_major
    assert_equal "Changed $1.00 to ZiG30.00", x.summary(@household)
    assert_ledger_consistent @household
  end

  test "C3: a bad rate is recorded as the rate of that transaction" do
    entry = exchange!(from_cents: 100, to_cents: 2_500)
    assert_equal Rational(25), entry.exchange.rate.per_major
  end

  test "R9: a fee kept by the changer is booked to exchange cost in the currency it was kept in" do
    entry = exchange!(from_cents: 1_000, to_cents: 30_000, fee_cents: 50)
    assert_equal 8_950, @groceries.reload.balance_cents
    cost = entry.postings.find { it.account_id == "exchange_cost" }
    assert_equal [ "USD", 50 ], [ cost.currency_code, cost.amount_cents ]
    assert_equal Rational(30), entry.exchange.rate.per_major, "the fee is never squeezed into the rate"
    assert_ledger_consistent @household
  end

  test "R10: refuses zero, the same envelope and two envelopes of one currency" do
    assert_raises(Ledger::Error) { exchange!(from_cents: 0) }
    assert_raises(Ledger::Error) { exchange!(to_cents: 0) }
    assert_raises(Ledger::Error) { exchange!(to: @groceries) }
    error = assert_raises(Ledger::Error) { exchange!(to: env(@household, "Transport")) }
    assert_match "Use Move cash", error.message
    assert_raises(Ledger::Error) { exchange!(fee_cents: -1) }
    assert_equal 1, @household.entries.count
  end

  test "undo mirrors every posting per currency and voids the exchange" do
    entry = exchange!
    reversal = Ledger::Reverse.call(household: @household, user: @user, entry_id: entry.id)
    assert entry.reload.voided?
    assert_equal "exchange", reversal.kind
    assert_equal 10_000, @groceries.reload.balance_cents
    assert_equal 0, @transport.reload.balance_cents
    assert_equal({ "USD" => 0, "ZWG" => 0 }, reversal.postings.group_by(&:currency_code).transform_values { |ps| ps.sum(&:amount_cents) })
    assert_ledger_consistent @household
  end

  test "AE4: the last rate for a pair is remembered with its date, and inverted exactly" do
    rates = Ledger::ExchangeRates.new(@household)
    assert_nil rates.last("USD", "ZWG")

    travel_to Time.zone.local(2026, 12, 9, 10) do
      exchange!(from_cents: 100, to_cents: 3_000)
    end
    remembered = rates.last("USD", "ZWG")
    assert_equal Rational(30), remembered.rate.per_major
    assert_equal Date.new(2026, 12, 9), remembered.on

    inverse = rates.last("ZWG", "USD")
    assert_equal Rational(1, 30), inverse.rate.per_major
    assert_equal Money.new(100, "USD"), inverse.rate.convert(Money.new(3_000, "ZWG"))
    assert_nil rates.last("USD", "ZAR")
  end

  test "an undone exchange is not remembered, the newest live one is" do
    first = exchange!(from_cents: 100, to_cents: 3_000)
    second = exchange!(from_cents: 100, to_cents: 3_200)
    assert_equal Rational(32), Ledger::ExchangeRates.new(@household).last("USD", "ZWG").rate.per_major
    Ledger::Reverse.call(household: @household, user: @user, entry_id: second.id)
    assert_equal Rational(30), Ledger::ExchangeRates.new(@household).last("USD", "ZWG").rate.per_major
    assert first.reload.reversible?
  end

  test "AE7: a rate change never touches a stored balance or a past entry" do
    first = exchange!(from_cents: 1_000, to_cents: 30_000)
    before = [ @groceries.reload.balance_cents, @transport.reload.balance_cents, first.postings.map(&:amount_cents) ]
    Ledger::ExchangeRates.new(@household).last("USD", "ZWG")
    exchange!(from_cents: 100, to_cents: 3_200)
    assert_equal before[2], first.reload.postings.map(&:amount_cents)
    assert_equal 30_000 + 3_200, @transport.reload.balance_cents
  end

  test "a typed rate gives the arriving amount, rounded half up" do
    assert_equal 3_250, Ledger::Exchange.to_cents_at("32.5", from_cents: 100, from: @groceries, to: @transport)
    assert_nil Ledger::Exchange.to_cents_at("x", from_cents: 100, from: @groceries, to: @transport)
  end

  test "AE5: a spend can't take its cash from another currency's envelope" do
    error = assert_raises(Ledger::Error) { spend!(@household, @transport, 1_000, cash: @groceries) }
    assert_match "Change the money first", error.message
    assert_equal 10_000, @groceries.reload.balance_cents
  end

  test "F1: change then pay books the exchange and the spend together" do
    spend = Ledger::ExchangeThenSpend.call(household: @household, user: @user,
      exchange: { from_id: @groceries.id, to_id: @transport.id, from_cents: 100, to_cents: 3_000 },
      spend: { budget_envelope_id: @transport.id, cash_envelope_id: @transport.id, amount_cents: 1_000, note: "Kombi" })
    assert_equal "spend", spend.kind
    assert_equal 9_900, @groceries.reload.balance_cents
    assert_equal 2_000, @transport.reload.balance_cents, "USD down $1, ZiG up 20"
    assert_equal %w[cash_in exchange spend], @household.entries.order(:id).pluck(:kind)
    assert_equal [ "ZWG" ], spend.postings.map(&:currency_code).uniq
    assert_ledger_consistent @household
  end

  test "F1: if the spend is refused, the exchange is not written either" do
    assert_raises(Ledger::Error) do
      Ledger::ExchangeThenSpend.call(household: @household, user: @user,
        exchange: { from_id: @groceries.id, to_id: @transport.id, from_cents: 100, to_cents: 3_000 },
        spend: { budget_envelope_id: @transport.id, cash_envelope_id: @transport.id, amount_cents: 0 })
    end
    assert_equal 10_000, @groceries.reload.balance_cents
    assert_equal 0, @household.exchanges.count
  end

  test "tenancy: another household's envelope can't be either side of an exchange" do
    other = create_household(name: "Other")
    theirs = other.envelopes.create!(name: "Their ZiG", currency_code: "ZWG")
    assert_raises(ActiveRecord::RecordNotFound) { exchange!(to: theirs) }
    assert_raises(ActiveRecord::RecordNotFound) { exchange!(from: theirs, to: @groceries) }
    assert_equal 0, theirs.reload.balance_cents
    assert_nil Ledger::ExchangeRates.new(other).last("USD", "ZWG")
  end
end
