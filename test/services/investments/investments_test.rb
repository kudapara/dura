require "test_helper"

# Investments are records fed by ledger entries: a payment leaves an envelope,
# the part toward the price is not an expense, the costs are, and every figure
# on the investment is derived from the payments that have not been undone.
class Investments::InvestmentsTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 12, 18, 12)
    @household = create_household(user: create_user("Kuda"), name: "Paradzayi family")
    @kuda = owner_of(@household)
    @tanaka = create_user("Tanaka")
    @household.memberships.create!(user: @tanaka, role: "member")
    @income = env(@household, "Groceries")
    cash_in!(@household, { @income => 200_000 })
    @stand = @household.investments.create!(name: "Stand 7001", payee: "Rawson Properties", created_by: @kuda,
      price: "16618", monthly_payment: "265", target_on: Date.new(2032, 12, 31))
    types = ChargeType.for(@household).index_by(&:name)
    @bank, @platform, @vat = types.values_at("Bank charge", "Platform fee", "VAT")
  end

  teardown { travel_back }

  def pay!(principal, charges = {}, user: @kuda, **opts)
    Investments::Pay.call(investment: @stand, user: user, envelope_id: @income.id, principal_cents: principal,
      charges: charges.map { |type, cents| { charge_type_id: type.id, amount_cents: cents } }, **opts)
  end

  test "F1: a payment leaves the envelope whole and the investment keeps the amount and the costs apart" do
    entry = pay!(50_000, { @platform => 1_680, @bank => 875 })
    assert_equal "investment", entry.kind
    assert_equal 200_000 - 52_555, @income.reload.balance_cents
    postings = entry.postings.map { [ it.account_type, it.account_id, it.amount_cents ] }
    assert_includes postings, [ "External", "investments", 50_000 ]
    assert_includes postings, [ "External", "expense", 2_555 ]
    assert_ledger_consistent(@household)

    s = @stand.summary
    assert_equal 50_000, s.paid_cents
    assert_equal 1_611_800, s.remaining_cents
    assert_equal 2_555, s.charges_cents
    assert_equal 52_555, s.paid_out_cents
    assert_equal 1_664_355, s.full_cost_cents
    assert_equal 3, s.percent
    assert_equal [ [ "Platform fee", 1_680 ], [ "Bank charge", 875 ] ], s.charges_by_type.map { [ it.charge_type.name, it.amount_cents ] }
    assert_equal({ "fee" => 2_555 }, s.charges_by_category)
    assert_equal 0, @household.spends.count, "not a spend: no envelope's budget is charged"
  end

  test "R4: a cost on its own is a payment; nothing at all is refused" do
    pay!(0, { @vat => 30_000 })
    s = @stand.summary
    assert_equal [ 0, 30_000, 30_000 ], [ s.paid_cents, s.charges_cents, s.paid_out_cents ]
    assert_equal({ "tax" => 30_000 }, s.charges_by_category)
    error = assert_raises(Ledger::Error) { pay!(0) }
    assert_match "how much went toward it", error.message
    assert_raises(Ledger::Error) { pay!(-5) }
    assert_raises(Ledger::Error) { pay!(100, { @bank => -1 }) }
  end

  test "R8: undoing the entry puts the cash back and the investment forgets the payment" do
    pay!(50_000, { @bank => 875 })
    entry = pay!(26_500, { @bank => 500 })
    Ledger::Reverse.call(household: @household, user: @kuda, entry_id: entry.id)
    assert_equal 200_000 - 50_875, @income.reload.balance_cents
    s = @stand.reload.summary
    assert_equal [ 50_000, 875, 1 ], [ s.paid_cents, s.charges_cents, s.payments.size ]
    assert_ledger_consistent(@household)
  end

  test "what was paid before Dura counts toward the price, and an open-ended investment has no remaining" do
    @stand.update!(paid_before: "1000")
    pay!(50_000)
    assert_equal 150_000, @stand.summary.paid_cents
    assert_equal 1_511_800, @stand.summary.remaining_cents

    shares = @household.investments.create!(name: "Old Mutual unit trust", created_by: @kuda)
    Investments::Pay.call(investment: shares, user: @kuda, envelope_id: @income.id, principal_cents: 10_000)
    s = shares.summary
    assert_not s.priced?
    assert_equal [ 10_000, 0, 10_000, 0 ], [ s.paid_cents, s.remaining_cents, s.full_cost_cents, s.percent ]
    assert_nil s.payments_to_go
  end

  test "R6: the plan says what a month needs and when the planned payment gets there" do
    pay!(50_000)
    s = @stand.summary
    assert_equal 73, s.months_left
    assert_equal (1_611_800 / 73.0).ceil, s.monthly_needed_cents
    assert_equal (1_611_800 / 26_500.0).ceil, s.payments_to_go
    assert_equal Date.new(2026, 12, 1) >> s.payments_to_go, s.projected_on
    assert s.on_track?
    assert_equal 50_000, s.this_month_cents
    @stand.update!(monthly_payment: "100")
    assert_not @stand.summary.on_track?
  end

  test "R7: who put in what follows whose money it was" do
    pay!(50_000, { @bank => 875 })
    pay!(10_000, {}, user: @tanaka)
    assert_equal [ [ "Kuda", 50_875 ], [ "Tanaka", 10_000 ] ], @stand.summary.by_member.map { [ it.user.first_name, it.amount_cents ] }
  end

  test "R12: a cost typed by name finds the type whatever the capitals, or adds it; two lines of one type merge" do
    Investments::Pay.call(investment: @stand, user: @kuda, envelope_id: @income.id, principal_cents: 1_000,
      charges: [ { name: "bank CHARGE", amount_cents: 100 }, { charge_type_id: @bank.id, amount_cents: 50 },
        { name: "IMTT", category: "tax", amount_cents: 20 }, { name: "", amount_cents: nil } ])
    imtt = @household.charge_types.find_by!(name: "IMTT")
    assert_equal "tax", imtt.category
    assert_equal [ [ "Bank charge", 150 ], [ "IMTT", 20 ] ], @stand.summary.charges_by_type.map { [ it.charge_type.name, it.amount_cents ] }
    assert_equal 9, @household.charge_types.count
  end

  test "R14: another currency, the piggy, an archived investment and another household's cost type are refused" do
    zig = @household.envelopes.create!(name: "ZiG notes", currency_code: "ZWG")
    error = assert_raises(Ledger::Error) { Investments::Pay.call(investment: @stand, user: @kuda, envelope_id: zig.id, principal_cents: 100) }
    assert_match "Change the money first", error.message
    assert_raises(Ledger::Error) { Investments::Pay.call(investment: @stand, user: @kuda, envelope_id: @household.piggy.id, principal_cents: 100) }

    other = create_household(name: "Moyo family")
    theirs = ChargeType.for(other).first
    assert_raises(Ledger::Error) { pay!(100, { theirs => 10 }) }
    assert_raises(ActiveRecord::RecordNotFound) do
      Investments::Pay.call(investment: @stand, user: @kuda, envelope_id: env(other, "Groceries").id, principal_cents: 100)
    end

    @stand.update!(status: "archived")
    assert_match "archived", assert_raises(Ledger::Error) { pay!(100) }.message
    assert_equal 200_000, @income.reload.balance_cents
  end

  test "the cost list starts with the defaults once, and refuses a second type of the same name" do
    assert_equal ChargeType::DEFAULTS.map(&:first), ChargeType.for(@household).map(&:name)
    ChargeType.for(@household)
    assert_equal 8, @household.charge_types.count
    assert_not @household.charge_types.new(name: "vat", category: "tax").valid?
  end

  test "an investment's default envelope must be the household's and hold its currency" do
    zig = @household.envelopes.create!(name: "ZiG notes", currency_code: "ZWG")
    assert_not @household.investments.new(name: "Car", created_by: @kuda, envelope: zig, currency_code: "USD").valid?
    assert @household.investments.new(name: "Car", created_by: @kuda, envelope: zig).valid?, "takes the envelope's currency"
    assert_not @household.investments.new(name: "Car", created_by: @kuda, price: "100", paid_before: "200").valid?
    assert_not @household.investments.new(name: "Car", created_by: @kuda, price: "abc").valid?
  end
end
