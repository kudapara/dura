require "test_helper"

# Shopping lists: a plan, not money. Items, claims and ticks never touch the
# ledger; finishing the shop records one spend through Ledger::RecordSpend.
class GroceriesTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  setup do
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    @tafadzwa = create_user("Tafadzwa")
    @household.memberships.create!(user: @tafadzwa, role: "member")
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
    cash_in!(@household, { @groceries => 5_000, @transport => 2_000 })
    @list = @household.grocery_lists.create!(name: "Groceries", envelope: @groceries, created_by: @rudo)
  end

  def add(name, user: @rudo, **opts) = Groceries::AddItem.call(list: @list, user: user, name: name, **opts)

  def confirmed_scan!(lines, status: "confirmed")
    scan = @household.receipt_scans.create!(user: @rudo, source: "email", email_text: "x", status: status,
      confirmed_at: (Time.current if status == "confirmed"))
    lines.each_with_index { |(name, cents), i| scan.items.create!(name: name, amount_cents: cents, position: i) }
    scan
  end

  test "adding suggests the aisle and keeps who added it; the ledger is untouched" do
    entries = @household.entries.count
    item = add("Fresh milk", user: @tafadzwa, quantity: "2 litres")
    assert_equal "dairy", item.aisle
    assert_equal @tafadzwa, item.added_by
    assert_equal "2 litres", item.quantity
    assert_nil item.estimate_cents
    assert_equal "produce", add("Milk", aisle: "produce").aisle, "the person's aisle wins"
    assert_equal entries, @household.entries.count
  end

  test "a blank estimate is prefilled from this household's confirmed receipts only" do
    confirmed_scan!([ [ "BAKERS INN BREAD", 120 ], [ "Bread loaf", 140 ], [ "Bread white", 100 ] ])
    confirmed_scan!([ [ "Bread", 9_999 ] ], status: "ready") # not confirmed: ignored
    other = create_household(name: "Other")
    other.receipt_scans.create!(user: owner_of(other), source: "email", email_text: "x", status: "confirmed",
      confirmed_at: Time.current).items.create!(name: "Rice", amount_cents: 500)

    bread = add("Bread")
    assert_equal 120, bread.estimate_cents, "the median of the matching lines"
    assert bread.from_history?
    assert_nil add("Rice").estimate_cents, "another household's receipts are never read"
    typed = add("Bread", estimate: "1.50")
    assert_equal 150, typed.estimate_cents
    assert_equal "member", typed.estimate_source
  end

  test "I'll get this: one member at a time, only they can unclaim, anyone can tick" do
    item = add("Rice")
    Groceries::Claim.call(item: item, user: @tafadzwa)
    assert_equal @tafadzwa, item.reload.claimed_by
    error = assert_raises(Groceries::Error) { Groceries::Claim.call(item: item, user: @rudo) }
    assert_equal "Tafadzwa is already getting this.", error.message
    assert_raises(Groceries::Error) { Groceries::Claim.call(item: item, user: @rudo, claim: false) }

    Groceries::Tick.call(item: item, user: @rudo)
    item.reload
    assert item.ticked?
    assert_equal @rudo, item.ticked_by

    Groceries::Claim.call(item: item, user: @tafadzwa, claim: false)
    assert_not item.reload.claimed?
    Groceries::Tick.call(item: item, user: @tafadzwa, tick: false)
    assert_not item.reload.ticked?
  end

  test "the summary adds up unticked estimates and warns against the envelope's cash and budget" do
    add("Rice", estimate: "20")
    add("Oil", estimate: "25")
    add("Salt")
    ticked = add("Bread", estimate: "3")
    Groceries::Tick.call(item: ticked, user: @rudo)

    summary = Groceries::Summary.new(@list.reload)
    assert_equal 4_500, summary.still_to_buy_cents
    assert_equal 1, summary.unestimated_count
    assert_equal 300, summary.ticked_estimate_cents
    assert_equal 5_000, summary.cash_left_cents
    assert_equal 12_000, summary.budget_left_cents
    assert_not summary.over_cash?

    add("Meat", estimate: "10")
    summary = Groceries::Summary.new(@list.reload)
    assert summary.over_cash?, "$55.00 to buy, $50.00 in Groceries"
    assert_equal %w[meat pantry], summary.by_aisle.map(&:first), "aisles in their fixed order"
  end

  test "finishing records one spend through the ledger and keeps unticked items for next time" do
    bread = add("Bread", estimate: "3")
    milk = add("Milk", estimate: "2")
    rice = add("Rice", estimate: "20")
    [ bread, milk ].each { Groceries::Tick.call(item: it, user: @tafadzwa) }

    entry = Groceries::FinishShop.call(list: @list, user: @tafadzwa, amount_cents: 520)
    assert_equal "spend", entry.kind
    assert_equal @groceries.id, entry.spend.budget_envelope_id
    assert_equal @groceries.id, entry.spend.cash_envelope_id
    assert_equal 520, entry.spend.amount_cents
    assert_equal "Groceries: Bread, Milk", entry.note
    assert_equal 4_480, @groceries.reload.balance_cents
    assert_ledger_consistent(@household)

    assert [ bread, milk ].all? { it.reload.done? && it.entry_id == entry.id }
    assert_not rice.reload.done?
    assert_equal [ rice ], @list.items.open.to_a

    error = assert_raises(Groceries::Error) { Groceries::FinishShop.call(list: @list, user: @rudo, amount_cents: 100) }
    assert_equal "Tick what you bought first.", error.message
  end

  test "finishing can pay from another envelope's cash (an IOU) and refuses bad amounts without touching items" do
    item = add("Bread", estimate: "3")
    Groceries::Tick.call(item: item, user: @rudo)
    assert_raises(Ledger::Error) { Groceries::FinishShop.call(list: @list, user: @rudo, amount_cents: nil) }
    assert_not item.reload.done?, "a refused spend leaves the list as it was"

    entry = Groceries::FinishShop.call(list: @list, user: @rudo, amount_cents: 300, cash_envelope_id: @transport.id)
    assert entry.spend.borrowed?
    assert_equal 1_700, @transport.reload.balance_cents
    assert_ledger_consistent(@household)
  end

  test "finishing needs an envelope and can't reach another household's" do
    @list.update!(envelope: nil)
    Groceries::Tick.call(item: add("Bread"), user: @rudo)
    assert_raises(Groceries::Error) { Groceries::FinishShop.call(list: @list, user: @rudo, amount_cents: 100) }
    other = create_household(name: "Other")
    assert_raises(ActiveRecord::RecordNotFound) do
      Groceries::FinishShop.call(list: @list, user: @rudo, amount_cents: 100, budget_envelope_id: env(other, "Groceries").id)
    end
    assert_equal 0, other.spends.count
  end

  test "clearing takes ticked items off without a spend" do
    ticked = add("Bread")
    kept = add("Milk")
    Groceries::Tick.call(item: ticked, user: @rudo)
    entries = @household.entries.count
    assert_equal 1, Groceries::ClearTicked.call(list: @list, user: @rudo)
    assert ticked.reload.done?
    assert_nil ticked.entry_id
    assert_not kept.reload.done?
    assert_equal entries, @household.entries.count
  end

  test "a confirmed receipt ticks the open items it clearly names" do
    bread = add("Bread")
    eggs = add("Eggs")
    brown = add("Brown sugar")
    other_list = @household.grocery_lists.create!(name: "Bulk", created_by: @rudo)
    bulk_eggs = Groceries::AddItem.call(list: other_list, user: @rudo, name: "Eggs")
    scan = @household.receipt_scans.create!(user: @rudo, source: "email", email_text: "OK Mart", status: "ready")

    Receipts::Confirm.call(scan: scan, user: @tafadzwa, lines: [
      { name: "BAKERS INN BREAD", amount: "1.20", envelope_id: @groceries.id },
      { name: "Eggs 30", amount: "5", envelope_id: @groceries.id },
      { name: "White sugar", amount: "2", envelope_id: @groceries.id }
    ])
    assert bread.reload.ticked?
    assert_equal scan.id, bread.receipt_scan_id
    assert_equal @tafadzwa, bread.ticked_by
    assert eggs.reload.ticked?
    assert bulk_eggs.reload.ticked?
    assert_not brown.reload.ticked?, "brown sugar is not white sugar"
    assert_not bread.done?, "ticking from a receipt never finishes the shop"
  end

  test "the broadcaster sends the list to the household's groceries stream only" do
    add("Bread")
    stream = Turbo::StreamsChannel.send(:stream_name_from, [ @household, :groceries ])
    other = create_household(name: "Other")
    assert_no_broadcasts(Turbo::StreamsChannel.send(:stream_name_from, [ other, :groceries ])) do
      assert_broadcasts(stream, 4) do # summary, items, the lists-page card, partner toast
        Groceries::Broadcaster.new(@list, actor: @rudo, message: "added Bread").broadcast
      end
    end
  end

  test "the same item, whatever the quantity or plural" do
    assert Groceries::Matcher.same_item?("2 kg rice", "Rice")
    assert Groceries::Matcher.same_item?("Onions", "onion")
    assert_not Groceries::Matcher.same_item?("Brown bread", "Bread")
    assert_not Groceries::Matcher.same_item?("Milk", "Maas")
  end

  test "adding several: through AddItem, what is open already left off, one broadcast" do
    add("Bread")
    stream = Turbo::StreamsChannel.send(:stream_name_from, [ @household, :groceries ])
    added, skipped = nil
    assert_broadcasts(stream, 3) do # summary, items, card; the others are told once, through Notifications
      added, skipped = Groceries::AddItems.call(list: @list, user: @tafadzwa,
        items: [ { name: "Milk", quantity: "2 litres" }, { "name" => "bread" }, { name: "Mince" }, { name: "milk" } ])
    end
    assert_equal [ "Milk", "Mince" ], added.map(&:name)
    assert_equal [ "bread", "milk" ], skipped
    assert_equal [ "dairy", "meat" ], added.map(&:aisle)
    assert_equal @tafadzwa, added.first.added_by
    assert_raises(Groceries::Error) { Groceries::AddItems.call(list: @list, user: @rudo, items: Array.new(21) { { name: "Thing #{it}" } }) }
    @list.update!(archived_at: Time.current)
    assert_raises(Groceries::Error) { Groceries::AddItems.call(list: @list, user: @rudo, items: [ { name: "Eggs" } ]) }
  end
end
