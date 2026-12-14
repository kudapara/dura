require "test_helper"

# Debts and the payoff plan over the API: the same services as the web,
# Idempotency-Key on writes, tenancy as 404s, money as cents plus display.
class DebtsApiTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 14, 12)
    @household = create_household(user: create_user("Rudo"), name: "Moyo family", goal_cents: 300_000)
    @rudo = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 50_000 })
    @token = Session.issue_token!(user: @rudo, name: "Rudo agent").token
  end

  teardown { travel_back }

  def api(method, path, params: nil, headers: {})
    send(method, "/api/v1#{path}", params: params, headers: headers.merge("Authorization" => "Bearer #{@token}"), as: params && :json)
    response.parsed_body
  end

  def hh(household = @household) = "/households/#{household.id}"

  def add!(key: nil, **params)
    api(:post, "#{hh}/debts", headers: key ? { "Idempotency-Key" => key } : {},
      params: { name: "Visa", kind: "credit_card", balance: "1000", rate: "12", minimum_payment: "100" }.merge(params))
  end

  test "add a debt, replay it, read the plan, pay, correct, archive and reopen" do
    body = add!(key: "visa-1")
    assert_response :created, body.inspect
    debt = body["data"]
    assert_equal [ "Visa", 100_000, "$1,000.00", 1_200, "12%", 10_000, 1_000 ],
      debt.values_at("name", "balance_cents", "balance", "annual_rate_bps", "annual_rate", "minimum_payment_cents", "monthly_interest_cents")
    assert_equal "added", debt["history"].sole["kind"]
    replay = add!(key: "visa-1")
    assert_equal debt["id"], replay["data"]["id"]
    assert_equal 1, @household.debts.count

    plan = api(:get, "#{hh}/debt_plan")["data"]
    assert_equal [ "highest_interest", 0, 11, "2027-11-01", 5_898, 0, 0 ],
      plan.values_at("strategy", "extra_cents", "months", "debt_free_on", "interest_cents", "months_sooner", "interest_saved_cents")
    assert_equal 11, plan.dig("minimums_only", "months")
    row = plan["debts"].sole
    assert_equal [ "external", debt["id"], 1, 11, "2027-11-01", false ],
      row.values_at("source", "id", "position", "payoff_month", "payoff_on", "never_pays_off")

    what_if = api(:get, "#{hh}/debt_plan?extra=100")["data"]
    assert_operator what_if["months"], :<, 11
    assert_operator what_if["months_sooner"], :>, 0
    assert_nil @household.reload.debt_plan, "a what-if saves nothing"

    paid = api(:post, "#{hh}/debts/#{debt["id"]}/pay", params: { amount: "100", note: "Dec" })
    assert_response :ok, paid.inspect
    assert_equal 90_000, paid.dig("data", "balance_cents")
    assert_equal 50_000, @groceries.reload.balance_cents, "nothing moved"

    spent = api(:post, "#{hh}/debts/#{debt["id"]}/pay", params: { amount: "100", record_spend_from: @groceries.id })
    assert_response :created, spent.inspect
    assert_equal "spend", spent.dig("data", "entry", "kind")
    assert_equal 80_000, spent.dig("data", "debt", "balance_cents")
    assert_equal spent.dig("data", "entry", "id"), spent.dig("data", "debt", "history").last["entry_id"]
    assert_equal 40_000, @groceries.reload.balance_cents

    too_much = api(:post, "#{hh}/debts/#{debt["id"]}/pay", params: { amount: "5000" })
    assert_response :unprocessable_entity
    assert_equal "ledger_error", too_much.dig("error", "code")

    corrected = api(:post, "#{hh}/debts/#{debt["id"]}/correct", params: { balance_cents: 85_000, note: "Statement" })
    assert_equal 85_000, corrected.dig("data", "balance_cents")
    assert_equal "corrected", corrected.dig("data", "history").last["kind"]

    edited = api(:patch, "#{hh}/debts/#{debt["id"]}", params: { name: "Visa gold", rate_bps: 1_800, balance: "1" })
    assert_equal [ "Visa gold", 1_800, 85_000 ], edited["data"].values_at("name", "annual_rate_bps", "balance_cents")

    archived = api(:delete, "#{hh}/debts/#{debt["id"]}")
    assert_equal "archived", archived.dig("data", "status")
    assert_empty api(:get, "#{hh}/debts")["data"]
    assert_equal 1, api(:get, "#{hh}/debts?status=archived")["data"].size
    assert_equal "active", api(:post, "#{hh}/debts/#{debt["id"]}/reopen").dig("data", "status")
    off = api(:post, "#{hh}/debts/#{debt["id"]}/paid_off")
    assert_equal [ "paid_off", 0 ], off["data"].values_at("status", "balance_cents")
  end

  test "the strategy and extra are saved for the household" do
    add!
    add!(name: "Edgars", kind: "store_account", balance: "200", rate: "0", minimum_payment: "20")
    body = api(:patch, "#{hh}/debt_plan", params: { strategy: "smallest_balance", extra: "50" })
    assert_response :ok, body.inspect
    assert_equal [ "smallest_balance", 5_000 ], body["data"].values_at("strategy", "extra_cents")
    assert_equal "Edgars", body["data"]["debts"].first["name"]
    assert_equal [ "smallest_balance", 5_000 ], api(:get, "#{hh}/debt_plan")["data"].values_at("strategy", "extra_cents")

    api(:patch, "#{hh}/debt_plan", params: { strategy: "biggest" })
    assert_response :unprocessable_entity
    api(:get, "#{hh}/debt_plan?strategy=biggest")
    assert_response :bad_request
    api(:patch, "#{hh}/debt_plan", params: { extra: "-5" })
    assert_response :bad_request
  end

  test "bad input is a clear error" do
    add!(name: "")
    assert_response :bad_request
    body = add!(name: "x" * 61)
    assert_response :unprocessable_entity
    assert_equal "invalid", body.dig("error", "code")
    add!(rate: "lots")
    assert_response :bad_request
    api(:post, "#{hh}/debts", params: { name: "No balance" })
    assert_response :bad_request
    api(:get, "#{hh}/debts?status=gone")
    assert_response :bad_request
  end

  test "another household's debts and plan are 404s" do
    other = create_household(name: "Theirs")
    theirs = Debts::Add.call(household: other, user: owner_of(other), attributes: { name: "Their card", balance: "500" })
    api(:get, "#{hh(other)}/debts")
    assert_response :not_found
    api(:get, "#{hh(other)}/debt_plan")
    assert_response :not_found
    api(:get, "#{hh}/debts/#{theirs.id}")
    assert_response :not_found
    api(:post, "#{hh}/debts/#{theirs.id}/pay", params: { amount: "1" })
    assert_response :not_found
    mine = add!["data"]
    api(:post, "#{hh}/debts/#{mine["id"]}/pay", params: { amount: "1", record_spend_from: env(other, "Groceries").id })
    assert_response :not_found
    assert_equal 50_000, theirs.reload.balance_cents
    assert_equal 100_000, @household.debts.find(mine["id"]).balance_cents
  end
end
