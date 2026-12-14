require "test_helper"

# Expected income and the month plan over the API: the same services as the
# web, Idempotency-Key on every write, tenancy as 404s, money as currency
# units, and the plan always labelled a plan.
class ExpectedIncomesApiTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 11, 12)
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    @groceries = env(@household, "Groceries")
    @source = @household.funding_sources.first
    cash_in!(@household, { @groceries => 50_000 })
    @token = Session.issue_token!(user: @rudo, name: "Rudo agent").token
  end

  teardown { travel_back }

  def api(method, path, params: nil, headers: {})
    send(method, "/api/v1#{path}", params: params, headers: headers.merge("Authorization" => "Bearer #{@token}"), as: params && :json)
    response.parsed_body
  end

  def incomes_path(household = @household) = "/households/#{household.id}/expected_incomes"

  def add_income!(key: "salary-1", **params)
    api(:post, incomes_path, headers: key ? { "Idempotency-Key" => key } : {},
      params: { name: "Salary", amount: "1200", funding_source_id: @source.id,
        expected_on: "2026-12-25", repeat: "monthly" }.merge(params))
  end

  test "add an expected income, list its dates, and replay the write" do
    body = add_income!
    assert_response :created, body.inspect
    income = body["data"]
    assert_equal "Salary", income["name"]
    assert_equal 120_000, income["amount_cents"]
    assert_equal "$1,200.00", income["amount"]
    assert_equal "2026-12-25", income["expected_on"]

    replay = add_income!
    assert_equal income["id"], replay["data"]["id"]
    assert_equal "true", response.headers["Idempotent-Replayed"]
    assert_equal 1, @household.expected_incomes.count

    list = api(:get, incomes_path)["data"]
    assert_equal [ "Salary" ], list["incomes"].map { it["name"] }
    assert_equal "2026-12-25", list["occurrences"].first["expected_on"]
    assert_equal 120_000, list["occurrences"].first["amount_cents"]
  end

  test "a cash-in answers a date: receive, unreceive, and the month plan reads it" do
    income = add_income!["data"]
    occurrence = api(:get, "#{incomes_path}/#{income["id"]}/occurrences")["data"].first
    assert_equal false, occurrence["received"]

    entry = @household.entries.where(kind: "cash_in").first
    received = api(:post, "#{incomes_path}/#{income["id"]}/occurrences/#{occurrence["id"]}/receive", params: { entry_id: entry.id })
    assert_response :ok, received.inspect
    assert_equal true, received["data"]["received"]
    assert_equal entry.id, received["data"]["received_entry_id"]

    plan = api(:get, "/households/#{@household.id}/plan")["data"]
    assert_equal true, plan["plan_not_balance"]
    assert_equal 120_000, plan.dig("expected_income", "expected_cents")
    assert_equal 120_000, plan.dig("expected_income", "received_cents")
    assert_equal 0, plan.dig("expected_income", "still_expected_cents")
    assert_equal 120_000, plan["left_after_commitments_cents"]

    undone = api(:delete, "#{incomes_path}/#{income["id"]}/occurrences/#{occurrence["id"]}/receive")
    assert_equal false, undone["data"]["received"]
    assert_nil undone["data"]["received_entry_id"]
  end

  test "the month plan counts bills still due and warns, and the payday split suggests" do
    add_income!(amount: "200")
    bill = api(:post, "/households/#{@household.id}/bills", headers: { "Idempotency-Key" => "rent-1" },
      params: { name: "Rent", amount: "300", due_on: "2026-12-20", envelope_id: @groceries.id, repeat: "none" })["data"]
    assert bill["id"]

    plan = api(:get, "/households/#{@household.id}/plan")["data"]
    assert_equal 20_000, plan.dig("expected_income", "expected_cents")
    assert_equal 30_000, plan.dig("bills", "still_due_cents")
    assert_equal(-10_000, plan["left_after_commitments_cents"])
    assert_equal [ "over_committed", "bill_before_income" ], plan["warnings"].map { it["code"] }

    payday = api(:get, "/households/#{@household.id}/payday_plan?cash=100")["data"]
    assert_equal "2026-12-25", payday["payday_on"]
    assert_equal 10_000, payday["allocated_cents"]
    assert_equal 0, payday["unallocated_cents"]
    assert_equal 10_000, payday["lines"].sum { it["amount_cents"] }
    assert_equal "bill", payday["lines"].first["reason"]

    api(:get, "/households/#{@household.id}/payday_plan?cash=0")
    assert_response :bad_request
  end

  test "edit and archive keep history, and another household is a 404" do
    income = add_income!["data"]
    saved = api(:patch, "#{incomes_path}/#{income["id"]}", params: { amount: "1250", note: "Includes bonus" })
    assert_equal 125_000, saved["data"]["amount_cents"]
    assert_equal "Includes bonus", saved["data"]["note"]

    archived = api(:delete, "#{incomes_path}/#{income["id"]}")
    assert archived["data"]["archived"]
    assert_empty api(:get, incomes_path)["data"]["incomes"]
    assert_equal "Salary", api(:get, "#{incomes_path}/#{income["id"]}")["data"]["name"]

    other = create_household(user: create_user("Tendai"), name: "Other family")
    api(:get, "/households/#{other.id}/expected_incomes/#{income["id"]}")
    assert_response :not_found
    api(:get, "/households/#{other.id}/plan")
    assert_response :not_found
  end
end
