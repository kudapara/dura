require "test_helper"

# Whose bill it is: splitting in integer cents (the odd cent is deterministic),
# Bills::Responsibility's checks, and the per-person month figures in
# Bills::Month (committed share, paid by the payer, still due).
class BillsPerPersonTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 12, 2, 12)
    @alex = create_user("Alex")
    @household = create_household(user: @alex, name: "Moyo family")
    @sam = create_user("Sam")
    @jo = create_user("Jo")
    @household.memberships.create!(user: @sam, role: "member")
    @household.memberships.create!(user: @jo, role: "member")
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 500_000 })
  end

  teardown { travel_back }

  def add_bill(amount_cents, responsibility = nil, name: "Rent", due_on: Date.new(2026, 12, 20))
    Bills::Create.call(household: @household, user: @alex, responsibility: responsibility,
      attributes: { name: name, amount_cents: amount_cents, due_on: due_on, repeat: "monthly", envelope_id: @groceries.id })
  end

  def month = Bills::Month.new(@household).prepare!
  def figures(user) = month.figures_for(user.id).to_h.values_at(:committed_cents, :paid_cents, :still_due_cents)
  def occurrence(bill) = bill.occurrences.find_by!(due_on: Date.new(2026, 12, 20))
  def ids(*users) = users.map(&:id).sort

  # --- Split ---------------------------------------------------------------

  test "an equal split gives the odd cents to the lowest user ids, and always adds up" do
    assert_equal({ 3 => 501, 7 => 500 }, Bills::Split.equal(1001, [ 7, 3 ]))
    assert_equal({ 1 => 34, 2 => 33, 3 => 33 }, Bills::Split.equal(100, [ 3, 1, 2 ]))
    assert_equal({ 1 => 2, 2 => 1, 3 => 1, 4 => 1 }, Bills::Split.equal(5, [ 1, 2, 3, 4 ]))
    assert_equal({ 9 => 0, 4 => 1 }.sort.to_h, Bills::Split.equal(1, [ 9, 4 ]).sort.to_h)
    [ 1, 2, 99, 100, 101, 1_000_003 ].each do |amount|
      assert_equal amount, Bills::Split.equal(amount, [ 5, 8, 13 ]).values.sum
    end
  end

  test "apportioning follows the weights, the largest remainder takes the odd cent, ties by user id" do
    assert_equal({ 1 => 6_000, 2 => 4_000 }, Bills::Split.apportion(10_000, { 1 => 3_000, 2 => 2_000 }))
    # 100 in thirds by weights 1:1:1, then 101 by 2:1 (67.33 / 33.67: the 0.67 remainder wins)
    assert_equal({ 1 => 67, 2 => 34 }, Bills::Split.apportion(101, { 1 => 2, 2 => 1 }))
    assert_equal({ 1 => 50, 2 => 50 }, Bills::Split.apportion(100, { 1 => 0, 2 => 0 }), "all-zero weights split equally")
  end

  # --- Responsibility --------------------------------------------------------

  test "existing bills are everyone's: equal shares between every member, no rows" do
    bill = add_bill(10_001)
    assert_equal "everyone", bill.split
    assert_empty bill.shares
    shares = bill.shares_for(10_001, ids(@alex, @sam, @jo))
    assert_equal 10_001, shares.values.sum
    assert_equal [ 3_334, 3_334, 3_333 ], ids(@alex, @sam, @jo).map { shares[it] }
  end

  test "one member's bill, a few members' equal bill, and custom shares" do
    mine = add_bill(9_000, { split: "equal", user_ids: [ @sam.id ] })
    assert_equal({ @sam.id => 9_000 }, mine.shares_for(9_000, ids(@alex, @sam, @jo)))

    pair = add_bill(1_001, { split: "equal", user_ids: [ @jo.id, @alex.id ] }, name: "Water")
    split = pair.shares_for(1_001, ids(@alex, @sam, @jo))
    assert_equal [ @alex.id, @jo.id ].sort, split.keys.sort
    assert_equal 501, split[[ @alex.id, @jo.id ].min], "the odd cent goes to the lowest user id"

    custom = add_bill(10_000, { split: "custom", shares: { @alex.id => 7_000, @sam.id => 3_000, @jo.id => 0 } }, name: "School")
    assert_equal "custom", custom.split
    assert_equal({ @alex.id => 7_000, @sam.id => 3_000 }, custom.shares_for(10_000, ids(@alex, @sam, @jo)))
    # "This one" changed on its own: the same proportions, still whole cents.
    assert_equal({ @alex.id => 7_001, @sam.id => 3_000 }, custom.shares_for(10_001, ids(@alex, @sam, @jo)))
  end

  test "custom shares must add up, be members, and not be negative; nothing is written when they don't" do
    error = assert_raises(ActiveRecord::RecordInvalid) do
      add_bill(10_000, { split: "custom", shares: { @alex.id => 6_000, @sam.id => 3_000 } })
    end
    assert_match "add up to $90.00, not $100.00", error.message
    assert_equal 0, @household.bills.count, "the bill rolls back with its shares"

    outsider = create_user("Outsider")
    create_household(user: outsider, name: "Other family")
    assert_raises(ActiveRecord::RecordInvalid) { add_bill(10_000, { split: "custom", shares: { outsider.id => 10_000 } }) }
    assert_raises(ActiveRecord::RecordInvalid) { add_bill(10_000, { split: "equal", user_ids: [ outsider.id ] }) }
    assert_raises(ActiveRecord::RecordInvalid) { add_bill(10_000, { split: "equal", user_ids: [] }) }
    assert_raises(ActiveRecord::RecordInvalid) { add_bill(10_000, { split: "custom", shares: { @alex.id => 11_000, @sam.id => -1_000 } }) }
    assert_raises(ActiveRecord::RecordInvalid) { add_bill(10_000, { split: "halves" }) }
    assert_equal 0, BillShare.count
  end

  test "changing the amount of a custom bill without new shares is refused; with shares it saves" do
    bill = add_bill(10_000, { split: "custom", shares: { @alex.id => 4_000, @sam.id => 6_000 } })
    error = assert_raises(ActiveRecord::RecordInvalid) { Bills::Edit.call(bill: bill, attributes: { amount_cents: 12_000 }) }
    assert_match "add up to $100.00, not $120.00", error.message
    assert_equal 10_000, bill.reload.amount_cents

    Bills::Edit.call(bill: bill, attributes: { amount_cents: 12_000 },
      responsibility: { split: "custom", shares: { @alex.id => 6_000, @sam.id => 6_000 } })
    assert_equal [ 6_000, 6_000 ], bill.reload.shares.map(&:share_cents)
    Bills::Edit.call(bill: bill, attributes: {}, responsibility: { split: "everyone" })
    assert_equal "everyone", bill.reload.split
    assert_empty bill.shares
  end

  test "a member who leaves stops being anyone's share; custom splits become equal between who is left" do
    custom = add_bill(9_000, { split: "custom", shares: { @alex.id => 3_000, @sam.id => 6_000 } })
    solo = add_bill(5_000, { split: "equal", user_ids: [ @sam.id ] }, name: "Phone")
    @groceries.update!(owner: @sam)

    @household.memberships.find_by!(user: @sam).destroy!

    assert_equal [ "equal", [ @alex.id ] ], [ custom.reload.split, custom.shares.map(&:user_id) ]
    assert_equal [ "everyone", [] ], [ solo.reload.split, solo.shares.to_a ]
    assert_nil @groceries.reload.owner_id
  end

  # --- Month figures -------------------------------------------------------

  test "per-person committed, paid and still due add up to the household's" do
    add_bill(10_001)                                                                 # everyone
    add_bill(6_000, { split: "equal", user_ids: [ @sam.id ] }, name: "Phone")       # Sam's
    add_bill(4_000, { split: "custom", shares: { @alex.id => 1_000, @jo.id => 3_000 } }, name: "Water")
    m = month
    people = [ @alex, @sam, @jo ].map { m.figures_for(it.id) }
    assert_equal m.committed_cents, people.sum(&:committed_cents)
    assert_equal m.still_due_cents, people.sum(&:still_due_cents)
    assert_equal [ 3_334 + 1_000, 3_334 + 6_000, 3_333 + 3_000 ], people.map(&:committed_cents)
    assert_equal 0, people.sum(&:paid_cents)
  end

  test "a payment counts for whoever paid it, and pays the bill for everyone (no IOU)" do
    phone = add_bill(6_000, { split: "equal", user_ids: [ @sam.id ] }, name: "Phone")
    Bills::Pay.call(household: @household, user: @alex, occurrence_id: occurrence(phone).id)

    assert_equal [ 0, 6_000, 0 ], figures(@alex), "Alex paid it: counted as Alex's payment"
    assert_equal [ 6_000, 0, 0 ], figures(@sam), "Sam's share is paid: nothing still due"
    assert_equal({ @alex.id => 6_000, @sam.id => 0, @jo.id => 0 }, month.paid_by_member)
    assert_equal [ @alex ], month.payers(occurrence(phone).reload)
  end

  test "still due goes to whoever hasn't paid their share" do
    rent = add_bill(9_000, { split: "equal", user_ids: [ @alex.id, @sam.id ] })
    Bills::Pay.call(household: @household, user: @alex, occurrence_id: occurrence(rent).id, amount_cents: 4_500)
    assert_equal [ 4_500, 4_500, 0 ], figures(@alex)
    assert_equal [ 4_500, 0, 4_500 ], figures(@sam)

    # Jo (not responsible) chips in 1,000: it's Jo's payment, and Sam owes less.
    Bills::Pay.call(household: @household, user: @jo, occurrence_id: occurrence(rent).id, amount_cents: 1_000)
    assert_equal [ 0, 1_000, 0 ], figures(@jo)
    assert_equal [ 4_500, 0, 3_500 ], figures(@sam)
    assert_equal month.still_due_cents, [ @alex, @sam, @jo ].sum { month.figures_for(it.id).still_due_cents }
  end

  test "an undone payment stops counting, and a skipped due date owes nothing" do
    rent = add_bill(9_000, { split: "equal", user_ids: [ @sam.id ] })
    entry = Bills::Pay.call(household: @household, user: @sam, occurrence_id: occurrence(rent).id)
    assert_equal [ 9_000, 9_000, 0 ], figures(@sam)
    Ledger::Reverse.call(household: @household, user: @sam, entry_id: entry.id)
    assert_equal [ 9_000, 0, 9_000 ], figures(@sam)

    Bills::Skip.call(occurrence: occurrence(rent))
    assert_equal [ 0, 0, 0 ], figures(@sam)
  end

  test "the member filter keeps the bills a member is responsible for or paid towards" do
    add_bill(10_000)
    phone = add_bill(6_000, { split: "equal", user_ids: [ @sam.id ] }, name: "Phone")
    add_bill(3_000, { split: "equal", user_ids: [ @jo.id ] }, name: "Gym")

    names = ->(m) { m.month_occurrences.map { it.bill.name }.sort }
    assert_equal %w[Gym Phone Rent], names.(Bills::Month.new(@household).prepare!)
    assert_equal %w[Phone Rent], names.(Bills::Month.new(@household, member_id: @sam.id).prepare!)
    assert_equal %w[Rent], names.(Bills::Month.new(@household, member_id: @alex.id).prepare!)

    Bills::Pay.call(household: @household, user: @alex, occurrence_id: occurrence(phone).id, amount_cents: 100)
    alex = Bills::Month.new(@household, member_id: @alex.id).prepare!
    assert_equal %w[Phone Rent], names.(alex)
    assert_equal 3_334, alex.totals.committed_cents
    assert_equal 100, alex.totals.paid_cents
  end
end
