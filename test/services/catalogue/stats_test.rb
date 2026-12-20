require "test_helper"

# Slices 3 to 5: what the purchase history says. Rhythm, what is due, price
# movement, cheaper shops and packs, bill suggestions, the itemised share.
class CatalogueStatsTest < ActiveSupport::TestCase
  setup do
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 500_000 })
    @today = @household.today
    @products = Catalogue::Products.new(@household)
  end

  def bought(name, cents, days_ago:, merchant: "OK Mart", size: nil, quantity: nil, estimated: false)
    on = @today - days_ago
    entry = spend!(@household, @groceries, cents, occurred_at: @household.zone.local(on.year, on.month, on.day, 12))
    PurchaseLine.create!(household: @household, product: @products.for(name), entry: entry, source: "manual", name: name,
      merchant: merchant, purchased_on: on, amount_cents: cents, size: size, quantity: quantity, estimated: estimated,
      currency_code: @household.currency_code)
  end

  def stats = Catalogue::Stats.new(@household)
  def of(name) = stats.products.find { it.product.name == name }

  test "rhythm comes from the median gap, and says when a thing is due" do
    [ 30, 23, 16, 9 ].each { bought("Bread", 120, days_ago: it) }
    [ 80, 50, 21 ].each { bought("Cooking oil", 450, days_ago: it) }
    bought("Rice", 300, days_ago: 40)
    bought("Rice", 300, days_ago: 5)
    bought("Kettle", 2_500, days_ago: 12)

    bread = of("Bread")
    assert_equal [ 4, 7, "staple", @today - 2 ], [ bread.times, bread.gap_days, bread.rhythm, bread.due_on ]
    assert_equal [ 30, "regular" ], [ of("Cooking oil").gap_days, of("Cooking oil").rhythm ]
    assert_equal [ nil, "occasional", nil ], [ of("Rice").gap_days, of("Rice").rhythm, of("Rice").due_on ]
    assert_equal "one_off", of("Kettle").rhythm

    assert_equal [ "Bread" ], stats.due.map { it.stats.product.name }
    assert_equal [ "Bread", "Cooking oil" ], stats.due(by: @today + 14).map { it.stats.product.name }
    assert_equal 120, stats.due.first.estimate_cents
    assert_equal "Kettle", stats.products.first.product.name, "biggest spend first"
  end

  test "an undone spend drops out of every figure" do
    [ 30, 20, 10 ].each { bought("Bread", 120, days_ago: it) }
    last = bought("Bread", 900, days_ago: 1)
    Ledger::Reverse.call(household: @household, user: @rudo, entry_id: last.entry_id)

    assert_equal [ 3, 360 ], [ of("Bread").times, of("Bread").total_cents ]
  end

  test "monthly cost is what the last ninety days average to" do
    [ 89, 50, 20 ].each { bought("Cooking oil", 450, days_ago: it) }
    assert_equal 450, of("Cooking oil").monthly_cents
    assert_equal 450, of("Cooking oil").total_cents((@today - 29)..@today)
  end

  test "prices come from printed amounts of the usual pack, per unit" do
    [ 60, 50, 40 ].each { bought("Milk", 100, days_ago: it, size: "1L") }
    bought("Milk", 240, days_ago: 30, size: "1 l", quantity: 2)
    bought("Milk", 120, days_ago: 20, size: "1L")
    bought("Milk", 130, days_ago: 10, size: "1L")
    bought("Milk", 999, days_ago: 5, size: "1L", estimated: true)
    bought("Milk", 400, days_ago: 3, size: "5L")

    milk = of("Milk")
    assert_equal 6, milk.basis.size, "the 1L pack, without the estimated line"
    assert_equal 0.2, milk.price_change, "100 a litre became 120"
    assert_equal 110, milk.unit_cents
    rise = milk.savings.find { it.kind == "rise" }
    assert rise.monthly_cents.positive?
    pack = milk.savings.find { it.kind == "pack" }
    assert_equal({ usual: "1L", bigger: "5L" }, pack.detail)
  end

  test "a cheaper shop the household already uses is pointed out" do
    [ 50, 40, 30 ].each { bought("Sugar", 300, days_ago: it, merchant: "OK Mart", size: "2kg") }
    bought("Sugar", 240, days_ago: 20, merchant: "Mohammed Mussa", size: "2kg")

    saving = of("Sugar").savings.find { it.kind == "shop" }
    assert_equal [ "OK Mart", "Mohammed Mussa" ], [ saving.detail[:usual].merchant, saving.detail[:cheapest].merchant ]
    assert_equal [ [ "Sugar" ] ], stats.savings("shop").map { |s, _| [ s.product.name ] }
    assert_empty stats.savings("pack")
  end

  test "need or nice-to-have is suggested until a member says" do
    bought("Chocolate", 200, days_ago: 3)
    bought("Bread", 120, days_ago: 3)
    bought("Kettle", 2_500, days_ago: 3)

    assert_equal [ "nice", true ], [ of("Chocolate").necessity, of("Chocolate").necessity_suggested? ]
    assert_equal "need", of("Bread").necessity
    assert_nil of("Kettle").necessity
    assert_equal [ "Chocolate" ], stats.nice_to_haves.map { it.product.name }

    @household.products.find_by!(name: "Chocolate").update!(necessity: "need")
    assert_equal [ "need", false ], [ of("Chocolate").necessity, of("Chocolate").necessity_suggested? ]
    assert_empty stats.nice_to_haves
  end

  test "something bought monthly for the same amount is suggested as a bill, once" do
    [ 90, 60, 30 ].each { bought("DStv", 2_500, days_ago: it) }
    [ 21, 14, 7 ].each { bought("Bread", 120, days_ago: it) }
    [ 90, 60, 30 ].each_with_index { |d, i| bought("Meat", 1_000 * (i + 1), days_ago: d) }
    [ 80, 50, 2 ].each { bought("Gas", 3_000, days_ago: it) }

    found = Catalogue::BillSuggestions.call(@household)
    assert_equal [ [ "DStv", "monthly", 2_500 ], [ "Bread", "weekly", 120 ] ],
      found.map { [ it.stats.product.name, it.repeat, it.amount_cents ] }
    assert_equal @today, found.first.next_on

    @household.bill_suggestion_dismissals.create!(product: @household.products.find_by!(name: "Bread"))
    Bills::Create.call(household: @household, user: @rudo, attributes: { name: "DStv subscription", amount_cents: 2_500,
      envelope_id: @groceries.id, due_on: @today + 5, repeat: "monthly" })
    assert_empty Catalogue::BillSuggestions.call(@household)
  end

  test "the itemised share is what the lines cover of the spend" do
    bought("Bread", 400, days_ago: 2)
    spend!(@household, @groceries, 600, occurred_at: 1.day.ago)
    spend!(@household, env(@household, "Transport").tap { cash_in!(@household, { it => 1_000 }) }, 500, occurred_at: 1.day.ago)

    range = (@today - 7)..@today
    cover = stats.coverage(range, envelope: @groceries)
    assert_equal [ 400, 1_000, 0.4 ], [ cover.itemised_cents, cover.spent_cents, cover.share ]
    assert_equal 1_500, stats.coverage(range).spent_cents
    assert_nil stats.coverage((@today - 400)..(@today - 300)).share
  end
end
