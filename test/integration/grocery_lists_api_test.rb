require "test_helper"

# Shopping lists over the API: the same Groceries services as the web,
# Idempotency-Key on writes, tenancy as 404s, money as a cents/display pair.
class GroceryListsApiTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    @tafadzwa = create_user("Tafadzwa")
    @household.memberships.create!(user: @tafadzwa, role: "member")
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
    cash_in!(@household, { @groceries => 5_000, @transport => 1_000 })
    @token = Session.issue_token!(user: @rudo, name: "Rudo agent").token
    @their_token = Session.issue_token!(user: @tafadzwa, name: "Tafadzwa phone").token
  end

  def api(method, path, params: nil, headers: {}, token: @token)
    send(method, "/api/v1#{path}", params: params, headers: headers.merge("Authorization" => "Bearer #{token}"), as: params && :json)
    response.parsed_body
  end

  def lists_path(household = @household) = "/households/#{household.id}/grocery_lists"

  test "make a list, add items, claim, tick and finish the shop" do
    body = api(:post, lists_path, params: { name: "Groceries" })
    assert_response :created, body.inspect
    list = body["data"]
    assert_equal @groceries.id, list["envelope_id"], "the groceries envelope by default"
    assert_equal 5_000, list.dig("summary", "envelope_cash_left_cents")
    assert list.dig("summary", "estimates_are_not_quotes")

    added = api(:post, "#{lists_path}/#{list["id"]}/items", headers: { "Idempotency-Key" => "milk-1" },
      params: { name: "Milk", quantity: "2 litres", estimate: "1.50" })
    assert_response :created, added.inspect
    item = added["data"]
    assert_equal [ "dairy", "Dairy", 150, "$1.50", "member" ],
      item.values_at("aisle", "aisle_name", "estimate_cents", "estimate", "estimate_source")
    assert_equal({ "id" => @rudo.id, "first_name" => "Rudo" }, item["added_by"])
    replay = api(:post, "#{lists_path}/#{list["id"]}/items", headers: { "Idempotency-Key" => "milk-1" },
      params: { name: "Milk", quantity: "2 litres", estimate: "1.50" })
    assert_equal item["id"], replay.dig("data", "id")
    assert_equal 1, @household.grocery_items.count, "a replay adds nothing"

    bread = api(:post, "#{lists_path}/#{list["id"]}/items", params: { name: "Bread", aisle: "pantry", estimate_cents: 120 })["data"]
    api(:post, "#{lists_path}/#{list["id"]}/items", params: { name: "Rice" })

    claimed = api(:post, "#{lists_path}/#{list["id"]}/items/#{item["id"]}/claim", token: @their_token)
    assert_equal "Tafadzwa", claimed.dig("data", "claimed_by", "first_name")
    refused = api(:post, "#{lists_path}/#{list["id"]}/items/#{item["id"]}/claim")
    assert_response :unprocessable_entity
    assert_equal "Tafadzwa is already getting this.", refused.dig("error", "message")

    [ item, bread ].each { api(:post, "#{lists_path}/#{list["id"]}/items/#{it["id"]}/tick") }
    shown = api(:get, "#{lists_path}/#{list["id"]}")["data"]
    assert_equal 3, shown["items"].size
    assert_equal [ 1, 2, 270, 1 ], shown["summary"].values_at("items_to_buy", "items_ticked", "ticked_estimate_cents", "items_without_estimate")

    finished = api(:post, "#{lists_path}/#{list["id"]}/finish", headers: { "Idempotency-Key" => "shop-1" },
      params: { paid_from_envelope_id: @transport.id })
    assert_response :created, finished.inspect
    entry = finished.dig("data", "entry")
    assert_equal "spend", entry["kind"]
    assert_equal 270, entry.dig("spend", "amount_cents"), "the estimates, when every ticked item has one"
    assert entry.dig("spend", "borrowed")
    assert_equal [ "Rice" ], finished.dig("data", "list", "items").map { it["name"] }
    assert_equal 730, @transport.reload.balance_cents
    assert_ledger_consistent(@household)

    done = api(:get, "#{lists_path}/#{list["id"]}/items", params: nil)["data"]
    assert_equal [ "Rice" ], done.map { it["name"] }
    get "/api/v1#{lists_path}/#{list["id"]}/items?include_done=true", headers: { "Authorization" => "Bearer #{@token}" }
    assert_equal entry["id"], response.parsed_body["data"].find { it["name"] == "Milk" }["entry_id"]
  end

  test "finishing without an amount needs every ticked item to have an estimate" do
    list = @household.grocery_lists.create!(name: "Groceries", envelope: @groceries, created_by: @rudo)
    Groceries::Tick.call(item: Groceries::AddItem.call(list: list, user: @rudo, name: "Salt"), user: @rudo)
    body = api(:post, "#{lists_path}/#{list.id}/finish", params: {})
    assert_response :bad_request
    assert_match "send amount", body.dig("error", "message")
    api(:post, "#{lists_path}/#{list.id}/finish", params: { amount: "0.80", note: "Spar" })
    assert_response :created
    assert_equal "Spar", @household.entries.order(:id).last.note
  end

  test "edit, remove, unclaim, untick, clear, rename and archive" do
    list = api(:post, lists_path, params: { name: "Bulk", envelope_id: nil })["data"]
    assert_nil list["envelope_id"]
    path = "#{lists_path}/#{list["id"]}"
    item = api(:post, "#{path}/items", params: { name: "Soap" })["data"]
    edited = api(:patch, "#{path}/items/#{item["id"]}", params: { name: "Bath soap", aisle: "care", estimate: "3" })["data"]
    assert_equal [ "Bath soap", "care", 300 ], edited.values_at("name", "aisle", "estimate_cents")
    assert_nil api(:patch, "#{path}/items/#{item["id"]}", params: { estimate: nil })["data"]["estimate_cents"]
    api(:patch, "#{path}/items/#{item["id"]}", params: { aisle: "garden" })
    assert_response :unprocessable_entity

    api(:post, "#{path}/items/#{item["id"]}/claim")
    assert_nil api(:delete, "#{path}/items/#{item["id"]}/claim")["data"]["claimed_by"]
    api(:post, "#{path}/items/#{item["id"]}/tick")
    assert_equal false, api(:delete, "#{path}/items/#{item["id"]}/tick")["data"]["ticked"]
    api(:post, "#{path}/items/#{item["id"]}/tick")
    cleared = api(:post, "#{path}/clear")
    assert_equal 1, cleared.dig("meta", "cleared")
    assert_empty cleared.dig("data", "items")

    gone = api(:post, "#{path}/items", params: { name: "Matches" })["data"]
    api(:delete, "#{path}/items/#{gone["id"]}")
    assert_not GroceryItem.exists?(gone["id"])

    renamed = api(:patch, path, params: { name: "Month-end bulk shop", envelope_id: @groceries.id })["data"]
    assert_equal [ "Month-end bulk shop", @groceries.id ], renamed.values_at("name", "envelope_id")
    assert api(:delete, path)["data"]["archived"]
    assert_empty api(:get, lists_path)["data"]
    assert_equal 1, api(:get, "#{lists_path}?include_archived=true")["data"].size
  end

  test "another household's lists, items and envelopes are 404s" do
    theirs = create_household(name: "Theirs")
    their_list = theirs.grocery_lists.create!(name: "Theirs", created_by: owner_of(theirs))
    their_item = Groceries::AddItem.call(list: their_list, user: owner_of(theirs), name: "Bread")

    api(:get, lists_path(theirs))
    assert_response :not_found
    api(:get, "#{lists_path}/#{their_list.id}")
    assert_response :not_found
    api(:post, "#{lists_path(theirs)}/#{their_list.id}/items/#{their_item.id}/tick")
    assert_response :not_found
    api(:post, lists_path, params: { name: "Sneaky", envelope_id: env(theirs, "Groceries").id })
    assert_response :not_found
    mine = @household.grocery_lists.create!(name: "Mine", envelope: @groceries, created_by: @rudo)
    Groceries::Tick.call(item: Groceries::AddItem.call(list: mine, user: @rudo, name: "Milk", estimate: "1"), user: @rudo)
    api(:post, "#{lists_path}/#{mine.id}/finish", params: { envelope_id: env(theirs, "Groceries").id })
    assert_response :not_found
    api(:post, "#{lists_path}/#{mine.id}/items/#{their_item.id}/tick")
    assert_response :not_found
    assert_not their_item.reload.ticked?
    assert_equal 0, theirs.entries.where(kind: "spend").count
  end
end
