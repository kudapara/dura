require "test_helper"

# Loans from the piggy over the API (tmp/BRIEF.md N13): the same services as
# the web, Idempotency-Key on every write, tenancy as 404s, and the borrower's
# pocket never showing up in what the household reads (N7).
class LoansApiTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 10, 28, 12)
    @household = create_household(user: create_user("Rudo"), name: "Moyo family", goal_cents: 300_000)
    @rudo = owner_of(@household)
    @tendai = create_user("Tendai")
    @household.memberships.create!(user: @tendai, role: "member")
    @piggy = @household.piggy
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @piggy => 250_000, @groceries => 20_000 })
    @rudo_token = Session.issue_token!(user: @rudo, name: "Rudo agent").token
    @tendai_token = Session.issue_token!(user: @tendai, name: "Tendai agent").token
  end

  teardown { travel_back }

  def api(method, path, params: nil, token: @tendai_token, headers: {})
    send(method, "/api/v1#{path}", params: params, headers: headers.merge("Authorization" => "Bearer #{token}"), as: params && :json)
    response.parsed_body
  end

  def loans_path(household = @household) = "/households/#{household.id}/loans"
  SEPT = Time.zone.local(2026, 9, 20, 12) # asked then, the plan starts 1 Oct (N22)

  def ask!(token: @tendai_token, **params)
    body = api(:post, loans_path, token: token,
      params: { kind: "personal", amount: "2000", months: 12, rate: "10", purpose: "Phone" }.merge(params))
    assert_response :created, body.inspect
    body["data"]
  end

  test "ask, approve and read a personal loan: L-1 trio, plan and history, no pocket data" do
    asked = back_then(SEPT) { ask! }
    assert_equal "pending", asked["status"]
    assert_equal({ "id" => @tendai.id, "first_name" => "Tendai" }, asked["borrower"])
    assert_equal [ 200_000, 200_000, "10%", "18%", 220_000 ],
      asked.values_at("money_lent_cents", "amount_paid_to_borrower_cents", "interest_rate_flat", "annual_equivalent", "total_cents")
    assert_equal true, asked.dig("you_can", "cancel")
    assert_equal false, asked.dig("you_can", "approve")
    assert_equal 250_000, @piggy.reload.balance_cents, "nothing moves before approval (D2)"

    api(:post, "#{loans_path}/#{asked["id"]}/approve", params: {})
    assert_response :unprocessable_entity
    assert_equal "ledger_error", response.parsed_body.dig("error", "code")

    approved = api(:post, "#{loans_path}/#{asked["id"]}/approve", token: @rudo_token, params: { note: "Go for it" })["data"]
    assert_response :ok
    assert_equal "open", approved["status"]
    assert_equal "Go for it", approved["decision_note"]
    assert_equal 12, approved["schedule"].size
    assert_equal [ 18_333 ] * 11 + [ 18_337 ], approved["schedule"].map { it["amount_cents"] }, "AE1"
    assert_equal %w[requested approved disbursed], approved["history"].map { it["kind"] }
    assert_equal 50_000, @piggy.reload.balance_cents

    table = api(:get, "/households/#{@household.id}", token: @rudo_token)["data"]
    assert_equal [ 50_000, 220_000 ], table["totals"].values_at("piggy_cents", "lent_out_cents")

    list = api(:get, loans_path, token: @rudo_token, params: nil)
    assert_equal [ asked["id"] ], list["data"].map { it["id"] }
    assert_equal true, list["data"].first["behind"]
    assert_equal [ asked["id"] ], api(:get, "#{loans_path}?status=behind", token: @rudo_token)["data"].map { it["id"] }
    assert_empty api(:get, "#{loans_path}?status=closed", token: @rudo_token)["data"]
    api(:get, "#{loans_path}?status=nope", token: @rudo_token)
    assert_response :bad_request

    get "/api/v1#{loans_path}/#{asked["id"]}", headers: { "Authorization" => "Bearer #{@rudo_token}" }
    assert_no_match(/pocket_id|pocket_entry|Spending/, response.body)
  end

  test "repay a personal loan from the pocket; the household sees its side only; undo reopens" do
    loan = Loan.find(back_then(SEPT) { ask! }["id"])
    Loans::Approve.call(loan: loan, user: @rudo)
    path = "#{loans_path}/#{loan.id}/repay"

    api(:post, path, token: @rudo_token, params: { amount: "100" })
    assert_response :unprocessable_entity
    assert_match "Only Tendai can repay", response.parsed_body.dig("error", "message")

    headers = { "Idempotency-Key" => "phone-2026-10" }
    first = api(:post, path, params: {}, headers: headers)
    assert_response :created, first.inspect
    assert_equal "loan", first.dig("data", "entry", "kind")
    assert_equal [ [ @piggy.id, 68_333 ] ], first.dig("data", "envelopes").map { [ it["id"], it["balance_cents"] ] }
    assert_equal 18_333, first.dig("data", "loan", "paid_cents"), "no amount = what's due now"
    assert_no_match(/Spending|pocket_id|pocket_entry/, response.body)

    again = api(:post, path, params: {}, headers: headers)
    assert_equal "true", response.headers["Idempotent-Replayed"]
    assert_equal first, again
    assert_equal 1, loan.events.where(kind: "repaid").count

    entry_id = first.dig("data", "loan", "history").find { it["kind"] == "repaid" }["entry_id"]
    api(:post, "/households/#{@household.id}/entries/#{entry_id}/reverse", params: {})
    assert_response :created
    assert_equal 0, loan.reload.paid_cents

    other = api(:post, path, params: { amount: "50", from_envelope_id: @groceries.id })
    assert_response :not_found, other.inspect
  end

  test "Legal P1-1/P1-3: high_annual_rate is set on a personal loan above 5% a year, never on a joint one" do
    assert_equal true, ask!["high_annual_rate"], "10% flat over 12 months is about 18% a year"
    assert_equal false, ask!(rate: "0")["high_annual_rate"]
    assert_equal false, ask!(amount_cents: 12_000, months: 1, rate: "0.42")["high_annual_rate"], "exactly 5.00%"
    rounded = ask!(amount_cents: 10_000, months: 1, rate: "0.45")
    assert_equal [ "5%", true ], rounded.values_at("annual_equivalent", "high_annual_rate"), "5.4% shows as about 5% and warns"
    joint = ask!(token: @rudo_token, kind: "joint", amount: "2000", months: 12, rate: "10", destination_envelope_id: @groceries.id)
    assert_equal [ "18%", false ], joint.values_at("annual_equivalent", "high_annual_rate")
  end

  test "joint loan: any member repays from a household envelope; skip, reschedule, forgive, close" do
    asked = ask!(token: @rudo_token, kind: "joint", amount_cents: 30_000, months: 3, rate: nil,
      destination_envelope_id: @groceries.id, purpose: "Date night")
    loan = Loan.find(asked["id"])
    assert_nil asked["borrower"]
    api(:post, "#{loans_path}/#{loan.id}/approve", params: {})
    assert_response :ok
    assert_equal 50_000, @groceries.reload.balance_cents

    skipped = api(:post, "#{loans_path}/#{loan.id}/skip", params: {})["data"]
    assert_equal %w[2026-12-01 2027-01-01 2027-02-01], skipped["schedule"].map { it["due_on"] }

    rescheduled = api(:post, "#{loans_path}/#{loan.id}/reschedule", params: { months: 2, start_on: "2026-11-01" })["data"]
    assert_equal [ 15_000, 15_000 ], rescheduled["schedule"].map { it["amount_cents"] }
    assert_equal 30_000, rescheduled["total_cents"]

    body = api(:post, "#{loans_path}/#{loan.id}/repay", params: { amount: "100", from_envelope_id: @groceries.id, note: "Bonus" })
    assert_response :created, body.inspect
    assert_equal 20_000, body.dig("data", "loan", "remaining_cents")

    api(:post, "#{loans_path}/#{loan.id}/forgive", token: @rudo_token, params: { amount: "200" })
    assert_response :unprocessable_entity, "the requester can't forgive a joint loan"
    closed = api(:post, "#{loans_path}/#{loan.id}/forgive", params: { amount: "200", note: "On us" })["data"]
    assert_equal "closed", closed["status"]
    assert_equal 0, closed["interest_paid_cents"]
    assert_equal %w[requested approved disbursed skipped rescheduled repaid forgiven closed], closed["history"].map { it["kind"] }
  end

  test "decline and cancel; the piggy limit is a ledger error; bad input is a 400" do
    a = ask!
    declined = api(:post, "#{loans_path}/#{a["id"]}/decline", token: @rudo_token, params: { note: "Not this month" })["data"]
    assert_equal [ "declined", "Not this month" ], declined.values_at("status", "decision_note")

    b = ask!
    api(:post, "#{loans_path}/#{b["id"]}/cancel", token: @rudo_token, params: {})
    assert_response :unprocessable_entity
    assert_equal "cancelled", api(:post, "#{loans_path}/#{b["id"]}/cancel", params: {})["data"]["status"]

    api(:post, loans_path, params: { kind: "personal", amount: "5000", months: 12 })
    assert_response :unprocessable_entity
    assert_match "The piggy has $2,500.00 in cash", response.parsed_body.dig("error", "message")
    api(:post, loans_path, params: { kind: "personal", amount: "lots", months: 12 })
    assert_response :bad_request
    api(:post, loans_path, params: { kind: "personal", amount: "20", months: "twelve" })
    assert_response :bad_request
    api(:post, loans_path, params: { kind: "personal", amount: "20" })
    assert_response :bad_request
    assert_equal 2, Loan.count
  end

  test "cash-in repayments: joint in the household, personal in the pocket" do
    joint = back_then(SEPT) do
      Loans::Request.call(household: @household, user: @rudo, kind: "joint", principal_cents: 30_000, months: 3,
        destination_envelope_id: @groceries.id, purpose: "Date night").tap { Loans::Approve.call(loan: it, user: @tendai) }
    end
    due = api(:get, "/households/#{@household.id}")["data"]["loan_repayments_due"]
    assert_equal [ [ joint.id, 10_000 ] ], due.map { [ it["loan_id"], it["due_cents"] ] }

    body = api(:post, "/households/#{@household.id}/cash_ins",
      params: { cash: "150", splits: { @groceries.id => "50" }, repayments: [ { loan_id: joint.id, amount: "100" } ] })
    assert_response :created, body.inspect
    assert_equal [ { "loan_id" => joint.id, "amount_cents" => 10_000, "remaining_cents" => 20_000 } ],
      body.dig("data", "repayments").map { it.slice("loan_id", "amount_cents", "remaining_cents") }
    assert_equal 230_000, @piggy.reload.balance_cents

    personal = Loan.find(back_then(SEPT) { ask!(amount: "100", months: 1, rate: "0") }["id"])
    Loans::Approve.call(loan: personal, user: @rudo)
    pocket = @tendai.reload.pocket
    pocket_due = api(:get, "/households/#{pocket.id}")["data"]["loan_repayments_due"]
    assert_equal [ personal.id ], pocket_due.map { it["loan_id"] }

    api(:post, "/households/#{pocket.id}/cash_ins", params: { cash: "100", repayments: { personal.id => "100" } })
    assert_response :created, response.body
    assert personal.reload.closed?

    api(:post, "/households/#{@household.id}/cash_ins", params: { cash: "10", repayments: { personal.id => "10" } })
    assert_response :unprocessable_entity, "a personal loan isn't repaid from the household's cash-in"
  end

  test "no loans in a pocket, the sample household or someone else's household" do
    Loans::Approve.call(loan: Loan.find(ask!(amount: "10", months: 1)["id"]), user: @rudo)
    pocket = @tendai.reload.pocket
    api(:get, "/households/#{pocket.id}/loans")
    assert_response :not_found

    stranger = create_household(user: create_user("Chipo"), name: "Chipo's")
    token = Session.issue_token!(user: owner_of(stranger), name: "x").token
    api(:get, loans_path, token: token)
    assert_response :not_found
    api(:post, "#{loans_path}/#{Loan.first.id}/forgive", token: token, params: { amount: "1" })
    assert_response :not_found
    api(:get, "/households/#{stranger.id}/loans/#{Loan.first.id}", token: token)
    assert_response :not_found
  end
end
