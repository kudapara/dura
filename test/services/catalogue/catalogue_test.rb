require "test_helper"

# The household's catalogue: every confirmed receipt line that went to an
# envelope becomes a purchase line on its spend, pointing at one product per
# thing bought. Records about spends, never money.
class CatalogueTest < ActiveSupport::TestCase
  setup do
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
    cash_in!(@household, { @groceries => 20_000, @transport => 5_000 })
  end

  def scan!(household = @household, merchant: "OK Mart")
    household.receipt_scans.create!(user: owner_of(household), source: "email", email_text: "x", status: "ready", merchant: merchant)
  end

  def confirm!(scan, lines)
    Receipts::Confirm.call(scan: scan, user: @rudo, lines: lines)
  end

  def line(name, amount, envelope = @groceries) = { name: name, amount: amount, envelope_id: envelope&.id }

  test "a line's name gives the product, the pack size and how many" do
    parsed = Catalogue::Naming.parse("Cooking oil 2L x2")
    assert_equal [ "Cooking oil", "2L", 2 ], [ parsed.product, parsed.size, parsed.quantity ]

    parsed = Catalogue::Naming.parse("BAKERS INN BREAD 700 g")
    assert_equal [ "Bakers inn bread", "700g", nil ], [ parsed.product, parsed.size, parsed.quantity ]

    assert_equal "Eggs 30", Catalogue::Naming.parse("Eggs 30").product
    assert_equal "2kg", Catalogue::Naming.parse("2kg").product, "a line that is only a size keeps its name"
    assert_nil Catalogue::Naming.parse("VAT 15%")
    assert_nil Catalogue::Naming.parse("Delivery")
    assert_equal Catalogue::Naming.key("Rice"), Catalogue::Naming.key("2 kg rice")
    assert_equal Catalogue::Naming.key("Onions"), Catalogue::Naming.key("onion")
    assert_not_equal Catalogue::Naming.key("Bread"), Catalogue::Naming.key("Brown bread")
  end

  test "confirming a receipt records what was bought against the spend, and the money is unchanged by it" do
    scan = scan!
    entries = confirm!(scan, [ line("Bread", "1.20"), line("Cooking oil 2L", "4.50"), line("Kombi", "2", @transport),
      line("VAT", "0.30"), line("Sweets", "1", nil) ])

    lines = @household.purchase_lines.order(:id).to_a
    assert_equal [ "Bread", "Cooking oil", "Kombi" ], lines.map { it.product.name }
    oil = lines.second
    assert_equal [ "Cooking oil 2L", "2L", 450, "OK Mart", "receipt" ], [ oil.name, oil.size, oil.amount_cents, oil.merchant, oil.source ]
    assert_equal @household.today, oil.purchased_on
    assert_equal @household.currency_code, oil.currency_code
    assert_equal "pantry", oil.product.aisle

    groceries_entry = entries.find { it.spend.budget_envelope_id == @groceries.id }
    assert_equal [ groceries_entry.id ], lines.first(2).map(&:entry_id).uniq
    assert_equal 600, groceries_entry.spend.amount_cents, "the VAT line is still paid for, it just isn't a product"
    assert_not_equal groceries_entry.id, lines.last.entry_id
    assert_ledger_consistent(@household)
  end

  test "the same thing on a later receipt is the same product, whatever the size or spelling" do
    confirm!(scan!, [ line("Rice 2kg", "3") ])
    confirm!(scan!(merchant: "Pick n Pay"), [ line("RICE 5 KG", "7"), line("Brown rice", "4") ])

    assert_equal [ "Brown rice", "Rice" ], @household.products.order(:name).pluck(:name)
    rice = @household.products.find_by!(name: "Rice")
    assert_equal [ [ "OK Mart", "2kg", 300 ], [ "Pick n Pay", "5KG", 700 ] ],
      rice.purchase_lines.order(:id).map { [ it.merchant, it.size, it.amount_cents ] }
  end

  test "what the reader said about a line is kept when the line is confirmed as read" do
    scan = scan!
    scan.items.create!(name: "Mazoe Orange 2L", amount_cents: 700, envelope: @groceries, position: 0,
      product_name: "Orange crush", quantity: 2, size: "2L")
    scan.items.create!(name: "Carrier bag levy", amount_cents: 10, envelope: @groceries, position: 1, quantity: 1)
    scan.items.create!(name: "Tomatos", amount_cents: 150, envelope: @groceries, position: 2, product_name: "Tomato", quantity: 1)

    confirm!(scan, [ line("Mazoe Orange 2L", "7"), line("Carrier bag levy", "0.10"), line("Tomatoes loose", "1.50") ])

    lines = @household.purchase_lines.order(:id).to_a
    assert_equal [ "Orange crush", "Tomatoes loose" ], lines.map { it.product.name },
      "the fee has no product; the renamed line is read from its new name"
    crush = lines.first
    assert_equal [ 2, "2L", 350 ], [ crush.quantity.to_i, crush.size, crush.unit_price_cents ]
    assert_nil lines.last.quantity
  end

  test "undoing the spend takes its lines out of the counts; editing the spend keeps them" do
    entries = confirm!(scan!, [ line("Bread", "1.20"), line("Kombi", "2", @transport) ])
    groceries_entry, transport_entry = entries.partition { it.spend.budget_envelope_id == @groceries.id }.map(&:first)

    revised = Ledger::ReviseSpend.call(household: @household, user: @rudo, entry_id: groceries_entry.id, amount_cents: 130)
    assert_equal [ revised.id ], @household.purchase_lines.live.joins(:product).where(products: { name: "Bread" }).pluck(:entry_id)

    Ledger::Reverse.call(household: @household, user: @rudo, entry_id: transport_entry.id)
    assert_equal [ "Bread" ], @household.purchase_lines.live.map { it.product.name }
    assert_equal 2, @household.purchase_lines.count, "the undone line is kept as history"
  end

  test "the backfill reads receipts confirmed before the catalogue, once" do
    scan = scan!
    confirm!(scan, [ line("Bread", "1.20"), line("Milk 1L x2", "2.40") ])
    PurchaseLine.delete_all
    Product.delete_all
    untouched = scan!

    assert_equal 2, Catalogue::Backfill.call
    assert_equal 0, Catalogue::Backfill.call, "a scan that has lines is left alone"
    milk = @household.purchase_lines.joins(:product).find_by!(products: { name: "Milk" })
    assert_equal [ 2, "1L" ], [ milk.quantity.to_i, milk.size ]
    assert_empty PurchaseLine.where(receipt_scan_id: untouched.id), "an unconfirmed scan records nothing"
  end

  test "each household has its own catalogue" do
    other = create_household(name: "Other")
    cash_in!(other, { env(other, "Groceries") => 1_000 })
    confirm!(scan!, [ line("Bread", "1.20") ])
    Receipts::Confirm.call(scan: scan!(other), user: owner_of(other), lines: [ { name: "Bread", amount: "1", envelope_id: env(other, "Groceries").id } ])

    assert_equal 1, @household.products.count
    assert_equal 1, other.products.count
    assert_not_equal @household.products.first.id, other.products.first.id
    assert_equal [ 120 ], @household.purchase_lines.pluck(:amount_cents)
  end

  test "a failure in the catalogue never stops the receipt being recorded" do
    original = Catalogue::RecordReceipt.method(:call)
    Catalogue::RecordReceipt.define_singleton_method(:call) { |_| raise "boom" }
    scan = scan!
    entries = confirm!(scan, [ line("Bread", "1.20") ])
    assert_equal 1, entries.size
    assert scan.reload.confirmed?
  ensure
    Catalogue::RecordReceipt.define_singleton_method(:call, original)
  end

  test "the full export carries the catalogue" do
    confirm!(scan!, [ line("Bread", "1.20") ])
    bread = @household.products.find_by!(name: "Bread")
    bread.update!(necessity: "need")
    Catalogue::Merge.call(from: @household.products.create!(name: "Loaf", key: "loaf", aisle: "pantry"), into: bread)
    data = JSON.parse(Households::Export.new(@household).to_json)
    assert_equal [ [ "Bread", "need", [ "loaf" ] ] ], data["products"].map { it.values_at("name", "necessity", "merged_names") }
    assert_equal [ [ 120, false ] ], data["purchase_lines"].map { it.values_at("amount_cents", "estimated") }
  end
end
