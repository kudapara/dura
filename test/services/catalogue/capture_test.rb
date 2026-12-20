require "test_helper"

# Slice 2: items for spends with no receipt, and keeping the catalogue tidy.
class CatalogueCaptureTest < ActiveSupport::TestCase
  setup do
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 50_000 })
    @list = @household.grocery_lists.create!(name: "Groceries", envelope: @groceries, created_by: @rudo)
  end

  def add(name, **opts) = Groceries::AddItem.call(list: @list, user: @rudo, name: name, **opts)
  def tick(item) = Groceries::Tick.call(item: item, user: @rudo)
  def lines = @household.purchase_lines.order(:id).to_a
  def product(name) = @household.products.find_by!(name: name)

  test "shares add up exactly" do
    assert_equal [ 334, 333, 333 ], Catalogue::Shares.split(1000, [ 1, 1, 1 ])
    assert_equal [ 250, 750 ], Catalogue::Shares.split(1000, [ 1, 3 ])
    assert_equal [ 0, 0 ], Catalogue::Shares.split(0, [ 1, 3 ])
  end

  test "finishing a shop records each ticked item, scaled to what was paid and marked estimated" do
    bread = add("Bread", estimate: "1.00")
    rice = add("Rice", quantity: "2 kg", estimate: "3.00")
    eggs = add("Eggs", quantity: "2")
    add("Soap")
    [ bread, rice, eggs ].each { tick(it) }

    entry = Groceries::FinishShop.call(list: @list, user: @rudo, amount_cents: 1_200)

    assert_equal %w[Bread Rice Eggs], lines.map { it.product.name }
    assert_equal 1_200, lines.sum(&:amount_cents), "the lines add up to the spend"
    assert_equal [ 200, 600, 400 ], lines.map(&:amount_cents), "eggs had no estimate, so it weighs the average"
    assert lines.all?(&:estimated)
    assert_equal [ "list" ], lines.map(&:source).uniq
    assert_equal [ entry.id ], lines.map(&:entry_id).uniq
    assert_equal "2kg", lines.second.size
    assert_equal 2, lines.third.quantity.to_i
    assert_equal bread.id, lines.first.grocery_item_id
  end

  test "an item ticked from a receipt is not recorded twice" do
    bread = add("Bread")
    milk = add("Milk")
    scan = @household.receipt_scans.create!(user: @rudo, source: "email", email_text: "x", status: "ready")
    Receipts::Confirm.call(scan: scan, user: @rudo, lines: [ { name: "Bread", amount: "1.20", envelope_id: @groceries.id } ])
    assert bread.reload.ticked?
    tick(milk)

    Groceries::FinishShop.call(list: @list, user: @rudo, amount_cents: 150)

    assert_equal [ [ "Bread", "receipt", 120 ], [ "Milk", "list", 150 ] ], lines.map { [ it.product.name, it.source, it.amount_cents ] }
  end

  test "a typed list reads names and optional amounts" do
    items = Catalogue::Itemise.parse("tomatoes 2.50\nonions, airtime $5\nEggs 30\n\n 2 ")
    assert_equal [ [ "tomatoes", 250 ], [ "onions", nil ], [ "airtime", 500 ], [ "Eggs", 3000 ], [ "2", nil ] ],
      items.map { [ it[:name], it[:amount_cents] ] }
  end

  test "listing what a spend was keeps given amounts and shares the rest" do
    entry = spend!(@household, @groceries, 1_000, note: "Market")

    Catalogue::Itemise.call(entry: entry, items: Catalogue::Itemise.parse("tomatoes 2.50\nonions\ncovo"))

    assert_equal [ [ "Tomatoes", 250, false ], [ "Onions", 375, true ], [ "Covo", 375, true ] ],
      lines.map { [ it.product.name, it.amount_cents, it.estimated ] }
    assert_equal [ "manual" ], lines.map(&:source).uniq

    Catalogue::Itemise.call(entry: entry, items: [ { name: "Tomatoes", amount_cents: 400 } ])
    assert_equal [ [ "Tomatoes", 400 ] ], lines.map { [ it.product.name, it.amount_cents ] }, "listing again replaces the list"
    assert_equal 3, @household.products.count, "products stay in the catalogue"
  end

  test "a typed list is refused when it cannot be right" do
    entry = spend!(@household, @groceries, 1_000)
    error = assert_raises(Catalogue::Error) { Catalogue::Itemise.call(entry: entry, items: Catalogue::Itemise.parse("beef 8\nbread 3")) }
    assert_match "more than the", error.message

    scan = @household.receipt_scans.create!(user: @rudo, source: "email", email_text: "x", status: "ready")
    from_receipt = Receipts::Confirm.call(scan: scan, user: @rudo, lines: [ { name: "Bread", amount: "1.20", envelope_id: @groceries.id } ]).first
    assert_raises(Catalogue::Error) { Catalogue::Itemise.call(entry: from_receipt, items: [ { name: "Bread", amount_cents: nil } ]) }

    Ledger::Reverse.call(household: @household, user: @rudo, entry_id: entry.id)
    assert_raises(Catalogue::Error) { Catalogue::Itemise.call(entry: entry.reload, items: [ { name: "Bread", amount_cents: nil } ]) }
    assert_empty @household.purchase_lines.where(entry_id: entry.id)
  end

  test "merging moves every line and later purchases follow the merge" do
    first = spend!(@household, @groceries, 700)
    Catalogue::Itemise.call(entry: first, items: Catalogue::Itemise.parse("Mazoe orange crush 4\nOrange juice 3"))
    crush, juice = product("Mazoe orange crush"), product("Orange juice")

    Catalogue::Merge.call(from: crush, into: juice)

    assert_equal [ "Orange juice" ], @household.products.pluck(:name)
    assert_equal 2, juice.purchase_lines.count
    later = spend!(@household, @groceries, 400)
    Catalogue::Itemise.call(entry: later, items: Catalogue::Itemise.parse("MAZOE ORANGE CRUSH 2L 4"))
    assert_equal 3, juice.purchase_lines.count, "the old name now lands on the merged product"
    assert_raises(Catalogue::Error) { Catalogue::Merge.call(from: juice, into: juice) }
  end

  test "a line can be moved to the item it really was" do
    entry = spend!(@household, @groceries, 500)
    Catalogue::Itemise.call(entry: entry, items: Catalogue::Itemise.parse("Bread 2\nBread 3"))
    bread = product("Bread")
    line = bread.purchase_lines.order(:id).last

    moved = Catalogue::MoveLine.call(line: line, name: "Brown bread")

    assert_equal "Brown bread", moved.name
    assert_equal [ 200 ], bread.purchase_lines.pluck(:amount_cents)
    Catalogue::MoveLine.call(line: bread.purchase_lines.first, name: "brown bread")
    assert_equal [ "Brown bread" ], @household.products.pluck(:name), "a product with nothing left is removed"
  end
end
