require "test_helper"

# Rules that live on the mukando models themselves.
class MukandoModelsTest < ActiveSupport::TestCase
  setup { travel_to Time.zone.local(2026, 11, 1, 9) }
  teardown { travel_back }

  # --- M10 / D-4: custody labels --------------------------------------------

  test "M10: a location label refuses any run of 5+ digits, separators and all" do
    group, users = mukando_group!(%w[Chipo Tsitsi])
    holder = mem(group, users["Tsitsi"])
    %w[12345 0772123456].each do |digits|
      refute group.locations.new(holder_member: holder, kind: "account", label: "EcoCash #{digits}").valid?
    end
    [ "CBZ 1234 5678", "0772-123-456", "4111.1111.1111.1111", "Acc 123/45" ].each do |label|
      location = group.locations.new(holder_member: holder, kind: "account", label: label)
      refute location.valid?, label
      assert_match(/can't hold an account, card or phone number/, location.errors.full_messages.to_sentence)
    end
    [ "Tsitsi — EcoCash", "Chipo — CBZ …1234", "Rudo — cash", "Nyasha — Monzo 2026" ].each do |label|
      assert group.locations.new(holder_member: holder, kind: "account", label: label).valid?, label
    end
    refute group.locations.new(holder_member: holder, kind: "wallet", label: "Tsitsi").valid?, "kind is cash or account"
  end

  test "M10: AddLocation is the keeper's, names a joined member and refuses a number" do
    group, users = mukando_group!(%w[Chipo Tsitsi])
    error = assert_raises(Mukando::Error) { location!(group, users["Tsitsi"], users["Tsitsi"], "Tsitsi — cash") }
    assert_equal "Only the keeper of Sisters circle can do that.", error.message
    error = assert_raises(Mukando::Error) { location!(group, users["Chipo"], users["Tsitsi"], "Tsitsi 0772 123 456", kind: "account") }
    assert_match(/Label can't hold an account, card or phone number/, error.message)
    location = location!(group, users["Chipo"], users["Tsitsi"], "Tsitsi — EcoCash", kind: "account")
    assert_equal "Tsitsi — EcoCash (account, held by Tsitsi)", location.name
  end

  # --- M8: share-out rounding -----------------------------------------------

  test "M8: largest remainder hands out every cent, in proportion, ties to the earlier member" do
    split = Mukando::ShareOut.method(:largest_remainder)
    assert_equal [ 3_334, 3_333, 3_333 ], split.(10_000, [ 1, 1, 1 ])
    assert_equal [ 2_000, 2_000, 2_000, 2_000 ], split.(8_000, [ 24_000 ] * 4)
    assert_equal [ 0, 0, 0 ], split.(0, [ 5, 5, 5 ])
    assert_equal [ 0, 0 ], split.(999, [ 0, 0 ]), "nobody saved: no interest to share"
    assert_equal [ 1, 0, 0 ], split.(1, [ 1, 1, 1 ])
    1_000.times do
      weights = Array.new(rand(1..30)) { rand(0..50_000) }
      total = rand(0..1_000_000)
      shares = split.(total, weights)
      next assert_equal(Array.new(weights.size, 0), shares) if weights.sum.zero?
      assert_equal total, shares.sum
      shares.each_with_index { |s, i| assert_in_delta total * weights[i].to_f / weights.sum, s, 1.0 }
    end
  end

  # --- M7 / L-2 / L-3: the loan charge and its APR ------------------------------

  test "M7/L-2: the charge is flat, rounded half up and never more than the principal" do
    assert_equal 4_000, Mukando::Loan.charge_for(40_000, 1_000)
    assert_equal 1, Mukando::Loan.charge_for(5, 1_000), "0.5 cent rounds up"
    assert_equal 40_000, Mukando::Loan.charge_for(40_000, 10_000)
    assert_equal 40_000, Mukando::Loan.charge_for(40_000, 12_000), "capped at the principal"
  end

  test "M7/L-3: APR is the IRR of one payment of the total on the due date" do
    assert_equal 1, Mukando::Loan.months_between(Date.new(2026, 12, 5), Date.new(2026, 12, 20))
    assert_equal 2, Mukando::Loan.months_between(Date.new(2026, 12, 5), Date.new(2027, 2, 5))
    assert_equal 3, Mukando::Loan.months_between(Date.new(2026, 12, 5), Date.new(2027, 2, 6))
    # 10% for one month = 120% a year, the same as Phase 1's one-instalment loan.
    assert_equal 12_000, Mukando::Loan.annual_equivalent_bps(40_000, 4_000, 1)
    assert_equal ::Loan.annual_equivalent_bps(40_000, 1_000, 1), Mukando::Loan.annual_equivalent_bps(40_000, 4_000, 1)
    # 10% over 2 months: (1.1^(1/2) - 1) x 12 = 58.6% -> 59%; over 3: 38.7% -> 39%.
    assert_equal 5_900, Mukando::Loan.annual_equivalent_bps(40_000, 4_000, 2)
    assert_equal 3_900, Mukando::Loan.annual_equivalent_bps(40_000, 4_000, 3)
    assert_equal 0, Mukando::Loan.annual_equivalent_bps(40_000, 0, 3)
    assert_equal 6_000, Mukando::Loan::ANNUAL_WARNING_BPS, "60% until Harvey's F-1 ruling (M7)"
  end

  test "M7: a 100% charge is refused by the database too" do
    group, users = mukando_group!(%w[Chipo Tsitsi])
    cycle = start_cycle!(group, users["Chipo"])
    assert_raises(ActiveRecord::StatementInvalid) do
      group.loans.insert_all!([ { cycle_id: cycle.id, borrower_member_id: mem(group, users["Tsitsi"]).id, principal_cents: 100,
        charge_bps: 10_000, charge_cents: 101, total_cents: 201, lent_on: Date.current, due_on: cycle.ends_on,
        created_at: Time.current, updated_at: Time.current } ])
    end
  end

  # --- R20 / R44: frozen rules -------------------------------------------------

  test "R44: a cycle's rules can't change once it has started; the plain-words rules read right" do
    group, users = mukando_group!
    cycle = start_cycle!(group, users["Chipo"])
    assert_raises(ActiveRecord::ReadonlyAttributeError) { cycle.update!(round_cents: 20_000) }
    assert_raises(ActiveRecord::ReadonlyAttributeError) { cycle.update!(loan_charge_bps: 0) }
    assert_equal 10_000, cycle.reload.round_cents
    assert_equal Date.new(2026, 11, 5), cycle.starts_on
    assert_equal Date.new(2027, 2, 5), cycle.ends_on
    assert_equal [
      "4 months, one for each member, from November 05, 2026 to February 05, 2027.",
      "Each month on day 5, every member pays $120: $100 to that month's recipient and $20 into the savings pool.",
      "Members can borrow from the savings pool. Each loan has one charge of 10% of the amount borrowed and is repaid by February 05, 2027.",
      "A missed payment shows as owed. There are no fines.",
      "At the end, each member gets back her savings plus a share of the loan charges, in proportion to what she saved, less anything she still owes."
    ], cycle.rules_lines
  end
end
