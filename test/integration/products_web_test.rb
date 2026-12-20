require "test_helper"

# "What we buy" on the web: the catalogue read back, what is due, where to
# cut, and the two small corrections (items on a spend, the right product).
class ProductsWebTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 18, 12)
    @household = create_household(user: create_user("Kuda"), name: "Paradzayi family")
    @kuda = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 5_000 })
    @today = @household.today
    @products = Catalogue::Products.new(@household)
    sign_in_with_household(@kuda, @household)
  end

  teardown { travel_back }

  def bought(name, cents, days_ago:, merchant: "OK Mart", size: nil)
    on = @today - days_ago
    entry = spend!(@household, @groceries, cents, occurred_at: @household.zone.local(on.year, on.month, on.day, 12))
    PurchaseLine.create!(household: @household, product: @products.for(name), entry: entry, source: "receipt", name: name,
      merchant: merchant, purchased_on: on, amount_cents: cents, size: size, currency_code: @household.currency_code)
  end

  def product(name) = @household.products.find_by!(name: name)

  test "an empty catalogue says how items get here, and the Money hub leads to it" do
    get products_path
    assert_response :success
    assert_select ".empty h2", "Nothing listed yet"
    get due_products_path
    assert_select ".empty h2", /Nothing due/
    get cuts_products_path
    assert_select ".empty h2", "Nothing to point at yet"
    get money_path
    assert_select "a#hub-buying[href=?]", products_path
  end

  test "the list shows each item with how often and how much, and says how much is itemised" do
    [ 22, 15, 8, 1 ].each { bought("Bread", 120, days_ago: it) }
    bought("Chocolate", 300, days_ago: 3)
    bought("Kettle", 2_500, days_ago: 200)
    spend!(@household, @groceries, 220, occurred_at: 2.days.ago)

    get products_path
    assert_select "#products tbody tr", 2
    assert_select "#product-#{product("Bread").id} td", text: "4"
    assert_select "#product-#{product("Bread").id} th .small", text: /Every 7 days/
    assert_select "#product-#{product("Chocolate").id} th .small", text: /Nice-to-have/
    assert_select "#coverage b", "78%", "780 of the 1,000 spent in 90 days has items"

    get products_path(period: "all", sort: "name")
    assert_equal %w[Bread Chocolate Kettle], css_select("#products tbody th .nm").map(&:text)
    get products_path(aisle: "pantry")
    assert_equal %w[Bread], css_select("#products tbody th .nm").map(&:text)
  end

  test "an item's page shows its rhythm, shops and purchases, and takes a need or nice-to-have" do
    [ 50, 40, 30 ].each { bought("Sugar", 300, days_ago: it, size: "2kg") }
    bought("Sugar", 240, days_ago: 20, merchant: "Mohammed Mussa", size: "2kg")
    sugar = product("Sugar")

    get product_path(sugar)
    assert_select "#product-times", "4 times"
    assert_select "#product-gap", "Every 10 days"
    assert_select "#product-shops .kv", 2
    assert_select "#product-lines li", 4
    assert_select "#necessity-note", /Dura's guess/

    patch product_path(sugar), params: { product: { necessity: "nice" } }
    assert_equal "nice", sugar.reload.necessity
    get product_path(sugar)
    assert_select "#necessity-note", /You chose this/
    get cuts_products_path
    assert_select "#cuts-nice li", 1
    assert_select "#cuts-shops li .small", text: /Mohammed Mussa/
  end

  test "what is due can be added to a shopping list, and a steady purchase offered as a bill" do
    [ 21, 14, 7 ].each { bought("Bread", 120, days_ago: it) }
    [ 90, 60, 30 ].each { bought("DStv", 2_500, days_ago: it) }
    bread, dstv = product("Bread"), product("DStv")

    get due_products_path
    assert_select "#due-items li", 2
    assert_select "#due-total", "$26.20"
    assert_select "#bill-suggestion-#{dstv.id} a[href*=?]", "bill%5Bname%5D=DStv"

    post due_products_path, params: { product_ids: [ bread.id ] }
    list = @household.grocery_lists.sole
    assert_redirected_to grocery_list_path(list)
    assert_equal [ "Bread" ], list.items.pluck(:name)
    assert_equal 120, list.items.first.estimate_cents
    get due_products_path
    assert_select "#due_#{bread.id}[disabled]"

    post not_a_bill_product_path(dstv)
    post not_a_bill_product_path(bread)
    get due_products_path
    assert_select ".bill-suggestion", 0

    get new_bill_path(bill: { name: "DStv", amount: "25.00", repeat: "monthly" })
    assert_select "#bill_name[value=DStv]"
  end

  test "the drafted shop says when the envelope won't cover it" do
    [ 21, 14, 7 ].each { bought("Beef", 1_500, days_ago: it) }
    assert_equal 500, @groceries.reload.balance_cents
    get due_products_path
    assert_select "#due-short", /\$10\.00 more than Groceries holds/
  end

  test "a spend can be listed item by item from its page" do
    entry = spend!(@household, @groceries, 1_000, note: "Market")
    get entry_path(entry)
    assert_select "a#list-items[href=?]", edit_entry_items_path(entry)

    patch entry_items_path(entry), params: { items: { text: "tomatoes 2.50\nonions" } }
    assert_redirected_to entries_path
    assert_equal [ [ "Tomatoes", 250 ], [ "Onions", 750 ] ], entry.purchase_lines.order(:id).map { [ it.product.name, it.amount_cents ] }
    get entry_path(entry)
    assert_select ".item-lines li", 2
    assert_select ".item-lines li b", text: /about \$7\.50/
    get edit_entry_items_path(entry)
    assert_select "#items_text", text: /tomatoes 2\.50\s+onions/

    patch entry_items_path(entry), params: { items: { text: "beef 20" } }
    assert_response :unprocessable_entity
    assert_select ".err", /more than the/
  end

  test "items can be merged, and one purchase moved to the item it was" do
    bought("Mazoe orange crush", 400, days_ago: 9)
    bought("Orange juice", 300, days_ago: 5)
    crush, juice = product("Mazoe orange crush"), product("Orange juice")

    post merge_product_path(crush), params: { into_id: juice.id }
    assert_redirected_to product_path(juice)
    assert_equal 2, juice.purchase_lines.count
    assert_not Product.exists?(crush.id)

    line = juice.purchase_lines.order(:id).first
    get edit_product_line_path(juice, line)
    assert_response :success
    patch product_line_path(juice, line), params: { line: { name: "Cordial" } }
    assert_redirected_to product_path(product("Cordial"))
    assert_equal 1, juice.purchase_lines.count
  end

  test "another household's items are not reachable" do
    bought("Bread", 120, days_ago: 1)
    other = create_household(name: "Other")
    theirs = other.products.create!(name: "Bread", key: "bread", aisle: "pantry")

    get product_path(theirs)
    assert_response :not_found
    post merge_product_path(product("Bread")), params: { into_id: theirs.id }
    assert_response :not_found
    patch product_path(theirs), params: { product: { necessity: "nice" } }
    assert_response :not_found
    assert_nil theirs.reload.necessity
  end
end
