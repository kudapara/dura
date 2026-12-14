require "test_helper"

# Bills over the API: the same services as the web, Idempotency-Key on every
# write, tenancy as 404s, and money as currency units in the JSON.
class BillsApiTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 11, 12)
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 100_000 })
    @token = Session.issue_token!(user: @rudo, name: "Rudo agent").token
  end

  teardown { travel_back }

  def api(method, path, params: nil, headers: {})
    send(method, "/api/v1#{path}", params: params, headers: headers.merge("Authorization" => "Bearer #{@token}"), as: params && :json)
    response.parsed_body
  end

  def bills_path(household = @household) = "/households/#{household.id}/bills"

  def add_bill!(key: "rent-1", **params)
    api(:post, bills_path, headers: key ? { "Idempotency-Key" => key } : {},
      params: { name: "Rent", amount: "300", due_on: "2026-12-05", envelope_id: @groceries.id, repeat: "monthly" }.merge(params))
  end

  test "add a bill, read the month, pay a due date, and replay a write" do
    body = add_bill!
    assert_response :created, body.inspect
    bill = body["data"]
    assert_equal "Rent", bill["name"]
    assert_equal 30_000, bill["amount_cents"]
    assert_equal "$300.00", bill["amount"]

    replay = add_bill!
    assert_equal bill["id"], replay["data"]["id"]
    assert_equal true, response.headers["Idempotent-Replayed"] == "true"
    assert_equal 1, @household.bills.count, "a replay records nothing new"

    month = api(:get, bills_path)["data"]
    assert_equal 30_000, month.dig("totals", "committed_cents")
    assert_equal 0, month.dig("totals", "paid_cents")
    assert_equal 30_000, month.dig("totals", "still_due_cents")
    due = month.dig("occurrences", "overdue").first
    assert_equal "2026-12-05", due["due_on"]
    assert_equal "unpaid", due["state"]
    assert_equal 30_000, due["remaining_cents"]

    paid = api(:post, "#{bills_path}/#{bill["id"]}/occurrences/#{due["id"]}/pay", params: { amount: "100" })
    assert_response :created, paid.inspect
    assert_equal "part_paid", paid.dig("data", "occurrence", "state")
    assert_equal 20_000, paid.dig("data", "occurrence", "remaining_cents")
    assert_equal "spend", paid.dig("data", "entry", "kind")
    assert_equal 90_000, @groceries.reload.balance_cents

    detail = api(:get, "#{bills_path}/#{bill["id"]}")["data"]
    assert_equal "part_paid", detail["occurrences"].find { it["due_on"] == "2026-12-05" }["state"]
  end

  test "skip, match and edit one due date" do
    bill = add_bill!["data"]
    due = api(:get, bills_path)["data"].dig("occurrences", "overdue").first

    assert_equal "skipped", api(:post, "#{bills_path}/#{bill["id"]}/occurrences/#{due["id"]}/skip", params: {})["data"]["state"]
    assert_equal "unpaid", api(:delete, "#{bills_path}/#{bill["id"]}/occurrences/#{due["id"]}/skip")["data"]["state"]

    spend = spend!(@household, @groceries, 12_000, user: @rudo)
    matched = api(:post, "#{bills_path}/#{bill["id"]}/occurrences/#{due["id"]}/match", params: { entry_id: spend.id })
    assert_equal "part_paid", matched["data"]["state"]
    assert_equal 12_000, matched["data"]["paid_cents"]

    edited = api(:patch, "#{bills_path}/#{bill["id"]}/occurrences/#{due["id"]}", params: { amount: "500" })
    assert_equal 50_000, edited["data"]["amount_cents"]
    assert_equal 30_000, @household.bills.find(bill["id"]).amount_cents, "the plan is untouched"
  end

  test "edit the plan: the bill follows, and archive keeps history" do
    bill = add_bill!["data"]
    saved = api(:patch, "#{bills_path}/#{bill["id"]}", params: { amount: "350", note: "Includes water" })
    assert_equal 35_000, saved["data"]["amount_cents"]
    assert_equal "Includes water", saved["data"]["note"]

    archived = api(:delete, "#{bills_path}/#{bill["id"]}")
    assert archived["data"]["archived"]
    assert_empty api(:get, bills_path)["data"]["bills"], "archived bills leave the list"
    assert_equal "Rent", api(:get, "#{bills_path}/#{bill["id"]}")["data"]["name"], "history still reads"
  end

  test "another household's bill is a 404, never a 403" do
    bill = add_bill!["data"]
    other = create_household(user: create_user("Tendai"), name: "Other family")
    api(:get, "/households/#{other.id}/bills/#{bill["id"]}")
    assert_response :not_found
    api(:get, "#{bills_path}/#{bill["id"]}")
    assert_response :ok
  end
end
