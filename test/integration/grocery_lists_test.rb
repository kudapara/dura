require "test_helper"

# Shopping lists on the web: lists, items by aisle, claims and ticks as Turbo
# Streams, the prefilled finish sheet (a normal spend), and private pockets.
class GroceryListsTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    @tafadzwa = create_user("Tafadzwa")
    @household.memberships.create!(user: @tafadzwa, role: "member")
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 5_000 })
    sign_in_as @rudo
  end

  def list! = @household.grocery_lists.create!(name: "Groceries", envelope: @groceries, created_by: @rudo)

  test "the table and the groceries envelope link to the lists" do
    get root_path
    assert_select "a#rail-shopping[href=?]", grocery_lists_path
    get plan_path
    assert_select "a#hub-shopping[href=?]", grocery_lists_path
    get envelope_path(@groceries)
    assert_select "a", text: /Start a shopping list/
    list = list!
    get envelope_path(@groceries)
    assert_select "a[href=?]", grocery_list_path(list), text: /Shopping list: Groceries/
    get envelope_path(env(@household, "Transport"))
    assert_select "a.shop-entry", count: 0
  end

  test "a new list defaults to the groceries envelope" do
    get new_grocery_list_path
    assert_select "input[name='grocery_list[name]'][value=?]", "Groceries"
    assert_select "select#grocery_list_envelope_id option[selected][value=?]", @groceries.id.to_s

    post grocery_lists_path, params: { grocery_list: { name: "Month-end bulk shop", envelope_id: @groceries.id } }
    list = @household.grocery_lists.last
    assert_redirected_to grocery_list_path(list)
    assert_equal @rudo, list.created_by
    assert_equal @groceries, list.envelope
  end

  test "add, claim and tick answer with Turbo Streams; the list groups by aisle" do
    list = list!
    post grocery_list_items_path(list), params: { item: { name: "Milk", quantity: "2 litres", estimate: "1.50" } }, as: :turbo_stream
    assert_response :success
    assert_match "turbo-stream", response.media_type
    item = list.items.last
    assert_equal "dairy", item.aisle
    assert_equal 150, item.estimate_cents

    get grocery_list_path(list)
    assert_select ".shop-aisle[aria-label=Dairy] .gi", text: /Milk/
    assert_select ".shop-summary .to-buy b", text: "~$1.50"
    assert_select ".shop-summary .left", text: /Left in Groceries\s*\$50\.00/

    post claim_grocery_list_item_path(list, item), as: :turbo_stream
    assert_equal @rudo, item.reload.claimed_by
    post tick_grocery_list_item_path(list, item), as: :turbo_stream
    assert item.reload.ticked?
    get grocery_list_path(list)
    assert_select ".trolley .gi", text: /Rudo got it/
    assert_select "a#finish-shop[href=?]", new_grocery_list_finish_path(list)
  end

  test "someone else's claim is refused politely" do
    list = list!
    item = Groceries::AddItem.call(list: list, user: @tafadzwa, name: "Rice")
    Groceries::Claim.call(item: item, user: @tafadzwa)
    post claim_grocery_list_item_path(list, item), as: :turbo_stream
    assert_response :unprocessable_entity
    assert_match "Tafadzwa is already getting this.", response.body
    assert_equal @tafadzwa, item.reload.claimed_by
  end

  test "finish the shop: the spend sheet is prefilled and saving records a normal spend" do
    list = list!
    bread = Groceries::AddItem.call(list: list, user: @rudo, name: "Bread", estimate: "1.20")
    milk = Groceries::AddItem.call(list: list, user: @rudo, name: "Milk", estimate: "2")
    rice = Groceries::AddItem.call(list: list, user: @rudo, name: "Rice")
    [ bread, milk ].each { Groceries::Tick.call(item: it, user: @rudo) }

    get new_grocery_list_finish_path(list)
    assert_select "input#finish_amount[value=?]", "3.20"
    assert_select "input#finish_note[value=?]", "Groceries: Bread, Milk"
    assert_select "select#finish_envelope_id option[selected][value=?]", @groceries.id.to_s

    post grocery_list_finish_path(list), params: { finish: { amount: "3.40", envelope_id: @groceries.id, note: "OK Mart" } }
    assert_redirected_to grocery_list_path(list)
    entry = @household.entries.order(:id).last
    assert_equal "spend", entry.kind
    assert_equal 340, entry.spend.amount_cents
    assert_equal "OK Mart", entry.note
    assert_equal 4_660, @groceries.reload.balance_cents
    assert [ bread, milk ].all? { it.reload.done? }
    assert_not rice.reload.done?

    post grocery_list_finish_path(list), params: { finish: { amount: "1", envelope_id: @groceries.id } }
    assert_response :unprocessable_entity
    assert_match "Tick what you bought first.", response.body
    get new_grocery_list_finish_path(list)
    assert_redirected_to grocery_list_path(list), "nothing ticked: back to the list"
  end

  test "a bad amount re-renders the finish sheet and changes nothing" do
    list = list!
    Groceries::Tick.call(item: Groceries::AddItem.call(list: list, user: @rudo, name: "Bread"), user: @rudo)
    post grocery_list_finish_path(list), params: { finish: { amount: "", envelope_id: @groceries.id } }
    assert_response :unprocessable_entity
    assert_select ".err"
    assert_equal 1, @household.entries.count
    assert_equal 1, list.items.open.count
  end

  test "edit, remove, clear and archive" do
    list = list!
    item = Groceries::AddItem.call(list: list, user: @rudo, name: "Soap")
    patch grocery_list_item_path(list, item), params: { item: { name: "Bath soap", aisle: "care", estimate: "" } }
    assert_redirected_to grocery_list_path(list)
    assert_equal [ "Bath soap", "care" ], [ item.reload.name, item.aisle ]

    gone = Groceries::AddItem.call(list: list, user: @rudo, name: "Matches")
    delete grocery_list_item_path(list, gone)
    assert_not GroceryItem.exists?(gone.id)

    Groceries::Tick.call(item: item, user: @rudo)
    post clear_grocery_list_path(list)
    assert item.reload.done?
    assert_nil item.entry_id

    post archive_grocery_list_path(list)
    assert list.reload.archived?
    get grocery_lists_path
    assert_select ".shop-lists", count: 0
  end

  test "a private pocket's list is invisible to the rest of the household" do
    pocket = Users::Pocket.find_or_create_for(@rudo, like: @household)
    pocket_list = pocket.grocery_lists.create!(name: "Just mine", created_by: @rudo)
    get grocery_list_path(pocket_list)
    assert_response :not_found, "even its owner opens it only from inside the pocket"
    sign_in_as @tafadzwa
    get grocery_list_path(pocket_list)
    assert_response :not_found
    get grocery_lists_path
    assert_no_match "Just mine", response.body
  end

  test "every row keeps one shape whatever its state, with a data-shopping-item hook" do
    list = list!
    milk = list.items.create!(household: @household, name: "Milk", quantity: "2 L", aisle: "dairy", estimate_cents: 150, added_by: @rudo)
    bread = list.items.create!(household: @household, name: "Bread", aisle: "pantry", added_by: @rudo)
    get grocery_list_path(list)
    assert_select "li.gi[data-shopping-item]", 2
    [ milk, bread ].each do |item|
      assert_select "li[data-shopping-item=?]", item.id.to_s do
        assert_select "button.tick[aria-label=?][aria-pressed=false]", "Tick #{item.name}"
        assert_select ".bd .nm", item.name
        assert_select ".est", 1, "the price slot is there even when empty"
        assert_select "button.claim[aria-label=?]", "I'll get #{item.name}"
        assert_select ".more-menu button[aria-label=?]", "Remove #{item.name}"
      end
    end
    assert_select "li[data-shopping-item=?] .qty", milk.id.to_s, text: "2 L"
    assert_select "li[data-shopping-item=?] .est", milk.id.to_s, text: "~$1.50"
    assert_select "form.tick-form[data-action=?]", "submit->grocery#tick", 2

    post tick_grocery_list_item_path(list, milk), as: :turbo_stream
    get grocery_list_path(list)
    assert_select ".trolley li[data-shopping-item=?]", milk.id.to_s do
      assert_select "button.tick[aria-pressed=true][aria-label=?]", "Untick Milk"
      assert_select ".est", "~$1.50"
    end
  end

  test "the add bar and the running total against the envelope" do
    list = list!
    list.items.create!(household: @household, name: "Rice", aisle: "pantry", estimate_cents: 2_000, added_by: @rudo)
    get grocery_list_path(list)
    assert_select ".shop.has-add-bar form#add_item.shop-add" do
      assert_select ".add-main input#item_name[required]"
      assert_select ".add-main button[type=submit]", text: "Add"
      assert_select ".add-more input#item_quantity"
      assert_select ".add-more select#item_aisle"
      assert_select ".add-more input#item_estimate"
    end
    assert_select ".shop-summary .meter[aria-label=?]", "The estimate is 40% of what's left in Groceries"
    assert_select ".shop-summary .meter.over", 0

    list.items.create!(household: @household, name: "Meat", aisle: "meat", estimate_cents: 4_000, added_by: @rudo)
    get grocery_list_path(list)
    assert_select ".shop-summary.is-over .meter.over.cash"
    assert_select ".shop-summary .note.warn", /more than the \$50\.00 in Groceries/
  end

  test "an empty list says so" do
    get grocery_list_path(list!)
    assert_select "#shop-empty h2", "The list is empty"
  end
end
